#
# Database Backup Tasks
# =====================
# Creates pg_dump backups in db/backups/ and cleans up old files.
#
# Create backup:    bundle exec rake db_backup:dump
# Full with prune:  bundle exec rake db_backup:full
# Cleanup old:      bundle exec rake "db_backup:cleanup[30]"
# Restore:          bundle exec rake "db_backup:restore[path/to/file.dump]"
# System cron:      0 3 * * * cd /var/www/musical-artifacts.com/current && bundle exec rake db_backup:full RAILS_ENV=production
#

require 'tempfile'

namespace :db_backup do
  BACKUP_DIR = Rails.root.join('db', 'backups')
  DEFAULT_KEEP = 30

  desc "Create a PostgreSQL database backup (custom format .dump)"
  task dump: :environment do
    config = db_config
    path = backup_path(config['database'])
    FileUtils.mkdir_p(BACKUP_DIR)

    env = pg_env(config)
    cmd = "pg_dump -Fc -f #{Shellwords.escape(path)} #{Shellwords.escape(config['database'])}"
    success = run_with_env(env, cmd)

    if success
      puts "Backup created: #{path}"
    else
      abort "db_backup:dump failed"
    end
  end

  desc "Restore a PostgreSQL database backup from a .dump file"
  task :restore, [:file] => :environment do |_t, args|
    file = args[:file]
    abort "Usage: rake 'db_backup:restore[path/to/file.dump]'" unless file
    abort "File not found: #{file}" unless File.exist?(file)

    if Rails.env.production?
      puts "WARNING: About to RESTORE the PRODUCTION database. This will OVERWRITE all data."
      print "Type 'yes' to confirm: "
      abort "Aborted" unless $stdin.gets.strip == 'yes'
    end

    config = db_config
    env = pg_env(config)
    db = Shellwords.escape(config['database'])

    list = Tempfile.new(['db_restore', '.list'])

    begin
      drop_cmd = "dropdb --if-exists #{db}"
      create_cmd = "createdb #{db} && psql -d #{db} -c 'CREATE EXTENSION IF NOT EXISTS plpgsql; CREATE EXTENSION IF NOT EXISTS hstore;'"

      list_cmd = "pg_restore -l #{Shellwords.escape(file)} | grep -v -E 'EXTENSION|SCHEMA - public' > #{Shellwords.escape(list.path)}"
      abort "Failed to read dump" unless run_with_env(env, list_cmd)

      restore_cmd = "pg_restore --no-owner --no-privileges -L #{Shellwords.escape(list.path)} -d #{db} #{Shellwords.escape(file)}"

      terminate_cmd = "psql -d postgres -c \"SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '#{config['database']}' AND pid <> pg_backend_pid();\""
      puts "Terminating existing connections to #{config['database']}..."
      abort "Failed to terminate connections" unless run_with_env(env, terminate_cmd)

      puts "Dropping existing database..."
      abort "Failed to drop database" unless run_with_env(env, drop_cmd)

      puts "Creating empty database..."
      abort "Failed to create database" unless run_with_env(env, create_cmd)

      puts "Restoring from #{file}..."
      abort "Restore failed!" unless run_with_env(env, restore_cmd)

      puts "Restore complete."
    ensure
      list.close!
    end
  end

  desc "Remove old backups, keeping the last N files"
  task :cleanup, [:keep] => :environment do |_t, args|
    keep = (args[:keep] || DEFAULT_KEEP).to_i
    files = Dir.glob(BACKUP_DIR.join('*.dump')).sort

    if files.size <= keep
      puts "Nothing to clean up (#{files.size} files, keeping #{keep})"
      next
    end

    files.first(files.size - keep).each do |f|
      File.delete(f)
      puts "Removed old backup: #{File.basename(f)}"
    end
  end

  desc "Create a backup and remove old backups (ideal for cron)"
  task full: [:dump, :cleanup]

  # --- helpers ---

  def db_config
    Rails.configuration.database_configuration[Rails.env]
  end

  def backup_path(database)
    timestamp = Time.current.strftime('%Y%m%d_%H%M%S')
    BACKUP_DIR.join("#{database}_#{timestamp}.dump").to_s
  end

  def pg_env(config)
    env = {}
    env['PGHOST']     = config['host']     if config['host']
    env['PGPORT']     = config['port'].to_s if config['port']
    env['PGUSER']     = (config['username'] || config['user']) if (config['username'] || config['user'])
    env['PGPASSWORD'] = config['password'] if config['password']
    env
  end

  def run_with_env(env, cmd)
    full_env = env.merge(ENV.to_h)
    system(full_env, cmd)
  end
end
