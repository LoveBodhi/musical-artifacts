require "test_helper"

class ReadOnlyModeTest < Capybara::Rails::TestCase
  setup do
    @setting = Setting.first
    @original_read_only = @setting.read_only?
    @setting.update!(read_only: true)

    @license = License.find('by')
    @user = FactoryBot.create(:user, email: 'readonly@example.com', password: 'password123')
    @admin = FactoryBot.create(:user, email: 'readonly-admin@example.com', password: 'password123', admin: true)
    @artifact = FactoryBot.create(:artifact, user: @user, approved: true, downloadable: true)
  end

  teardown do
    @setting.update!(read_only: @original_read_only)
  end

  test "read pages remain available and show the read-only notice" do
    visit artifacts_path

    assert_equal 200, page.status_code
    assert_content I18n.t('_other.read_only_mode')
    assert_no_link I18n.t('artifacts.index.new')
    assert_no_link I18n.t('_other.signup')
  end

  test "global message is shown together with the read-only notice" do
    @setting.update!(global_message: 'Service will be migrated on Friday.')

    visit artifacts_path

    assert_content I18n.t('_other.read_only_mode')
    assert_content 'Service will be migrated on Friday.'
  end

  test "global message is shown when not in read-only mode" do
    @setting.update!(read_only: false, global_message: 'Scheduled maintenance on Friday.')

    visit artifacts_path

    assert_no_content I18n.t('_other.read_only_mode')
    assert_content 'Scheduled maintenance on Friday.'
  end

  test "global message is not shown when blank" do
    @setting.update!(read_only: false, global_message: '')

    visit artifacts_path

    assert_no_content I18n.t('_other.read_only_mode')
  end

  test "login remains available" do
    login_with(@user, 'password123')

    assert_equal artifacts_path, current_path
  end

  test "creating an artifact is blocked" do
    login_with(@user, 'password123')

    assert_no_difference('Artifact.count') do
      page.driver.post artifacts_path, { artifact: { name: 'Blocked', author: 'Someone', license_id: @license.id } }
    end

    assert_equal 403, page.driver.status_code
  end

  test "updating and destroying an artifact are blocked" do
    login_with(@user, 'password123')

    page.driver.put artifact_path(@artifact), { artifact: { name: 'Changed' } }
    assert_equal 403, page.driver.status_code
    assert_equal @artifact.name, @artifact.reload.name

    assert_no_difference('Artifact.count') do
      page.driver.delete artifact_path(@artifact)
    end
    assert_equal 403, page.driver.status_code
  end

  test "favoriting an artifact is blocked" do
    login_with(@user, 'password123')

    assert_no_difference('Favorite.count') do
      page.driver.post favorite_artifact_path(@artifact)
    end

    assert_equal 403, page.driver.status_code
  end

  test "updating other settings is blocked" do
    login_with(@admin, 'password123')
    original_name = Setting.first.site_name

    page.driver.put settings_path, { setting: { site_name: 'Changed' } }

    assert_equal original_name, Setting.first.reload.site_name
  end

  test "admin dashboard remains readable but admin writes are blocked" do
    login_with(@admin, 'password123')

    visit admin_dashboard_path
    assert_equal 200, page.status_code

    assert_no_difference('Artifact.count') do
      page.driver.post admin_artifacts_path, { artifact: { name: 'Blocked', author: 'Someone', license_id: @license.id } }
    end
    assert_equal 403, page.driver.status_code
  end

  test "registration, password reset and oauth callbacks are blocked" do
    visit new_user_registration_path
    assert_equal 403, page.status_code

    assert_no_difference('User.count') do
      page.driver.post user_registration_path, { user: { username: 'blocked', email: 'blocked@example.com', password: 'password123', password_confirmation: 'password123' } }
    end
    assert_equal 403, page.driver.status_code

    visit new_user_password_path
    assert_equal 403, page.status_code

    visit '/users/auth/github/callback'
    assert_equal 403, page.status_code
  end

  test "session-only writes are still allowed" do
    page.driver.post '/locale/pt-BR'
    assert_equal 302, page.driver.status_code

    page.driver.post '/notifications/survey/dismiss'
    assert_equal 200, page.driver.status_code
  end

  test "downloads do not increment counters" do
    stored_file = StoredFile.create!(artifact: @artifact, file: fixture_file('audio.wav'))
    original_file_count = stored_file.download_count
    original_artifact_count = @artifact.download_count

    stored_file.increment_download_count

    assert_equal original_file_count, stored_file.reload.download_count
    assert_equal original_artifact_count, @artifact.reload.download_count
  end

  test "ability disables modifying actions" do
    user_ability = Ability.new(@user)
    admin_ability = Ability.new(@admin)

    assert_not user_ability.can?(:create, Artifact)
    assert_not user_ability.can?(:edit, @artifact)
    assert_not user_ability.can?(:update, @artifact)
    assert_not user_ability.can?(:destroy, @artifact)
    assert_not user_ability.can?(:favorite, @artifact)
    assert user_ability.can?(:read, @artifact)
    assert user_ability.can?(:download, @artifact)
    assert_not user_ability.can?(:update, @setting)

    assert admin_ability.can?(:read, @artifact)
    assert admin_ability.can?(:update, @setting)
    assert_not admin_ability.can?(:update, @artifact)
    assert_not admin_ability.can?(:destroy, @artifact)
    assert_not admin_ability.can?(:manage, :all)
  end

  test "admin can only toggle the read_only setting while in read-only mode" do
    login_with(@admin, 'password123')
    original_name = @setting.site_name

    page.driver.put settings_path, { setting: { read_only: 'false', site_name: 'Changed' } }

    assert_equal 302, page.driver.status_code
    @setting.reload
    assert_not @setting.read_only?
    assert_equal original_name, @setting.site_name
  end

  test "normal users cannot toggle the read_only setting" do
    login_with(@user, 'password123')

    page.driver.put settings_path, { setting: { read_only: 'false' } }

    assert_equal 302, page.driver.status_code
    assert @setting.reload.read_only?
  end

  test "settings page only shows the read_only setting while in read-only mode" do
    login_with(@admin, 'password123')

    visit edit_settings_path

    assert_equal 200, page.status_code
    assert page.has_field?('setting_read_only')
    assert page.has_no_field?('setting_site_name')
  end
end
