class AlignPerformanceIndexes < ActiveRecord::Migration
  disable_ddl_transaction!

  INDEXES = [
    {
      table: 'artifacts',
      old_name: 'index_artifacts_on_tsvector_metadata',
      new_name: 'artifacts_search_tsv_idx',
      create_sql: <<-SQL.squish
        CREATE INDEX CONCURRENTLY artifacts_search_tsv_idx ON artifacts
        USING GIN (to_tsvector('english',
          coalesce(name, '') || ' ' ||
          coalesce(description, '') || ' ' ||
          coalesce(author, '') || ' ' ||
          coalesce(extra_license_text, '')
        ))
      SQL
    },
    {
      table: 'tags',
      old_name: 'index_tags_on_lower_name',
      new_name: 'tags_lower_name_idx',
      create_sql: 'CREATE INDEX CONCURRENTLY tags_lower_name_idx ON tags (lower(name))'
    },
    {
      table: 'taggings',
      old_name: 'index_taggings_on_type_context_tag_id',
      new_name: 'taggings_type_ctx_tag_idx',
      create_sql: 'CREATE INDEX CONCURRENTLY taggings_type_ctx_tag_idx ON taggings (taggable_type, context, tag_id)'
    }
  ].freeze

  def up
    INDEXES.each do |index|
      if index_name_exists?(index[:table], index[:new_name])
        execute "DROP INDEX CONCURRENTLY #{index[:old_name]}" if index_name_exists?(index[:table], index[:old_name])
      elsif index_name_exists?(index[:table], index[:old_name])
        execute "ALTER INDEX #{index[:old_name]} RENAME TO #{index[:new_name]}"
      else
        execute index[:create_sql]
      end
    end
  end

  def down
    INDEXES.each do |index|
      next unless index_name_exists?(index[:table], index[:new_name])
      if index_name_exists?(index[:table], index[:old_name])
        execute "DROP INDEX CONCURRENTLY #{index[:new_name]}"
      else
        execute "ALTER INDEX #{index[:new_name]} RENAME TO #{index[:old_name]}"
      end
    end
  end

  private

  def index_name_exists?(table, name)
    connection.index_name_exists?(table, name, false)
  end
end
