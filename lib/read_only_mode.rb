module ReadOnlyMode
  SAFE_METHODS = %w[GET HEAD OPTIONS].freeze

  ALLOWED_WRITE_PATHS = [
    %r{\A/locale/[^/]+\z},
    %r{\A/notifications/[^/]+/dismiss\z},
    %r{\A/users/login\z},
    %r{\A/users/logout\z},
    %r{\A/api/auth_token\z},
    %r{\A/settings\z}
  ].freeze

  BLOCKED_PATHS = [
    %r{\A/users/auth(?:/|\z)},
    %r{\A/users/sign_up\z},
    %r{\A/users/edit\z},
    %r{\A/users/cancel\z},
    %r{\A/users/password(?:/|\z)}
  ].freeze

  def self.enabled?
    setting = Rails.cache.fetch("settings") { Setting.first }
    setting&.read_only? || false
  end

  def self.allowed?(request)
    return true unless enabled?

    path = request.path
    return false if BLOCKED_PATHS.any? { |pattern| pattern.match?(path) }
    return true if SAFE_METHODS.include?(request.request_method)

    ALLOWED_WRITE_PATHS.any? { |pattern| pattern.match?(path) }
  end

  class Middleware
    def initialize(app)
      @app = app
    end

    def call(env)
      request = ActionDispatch::Request.new(env)

      if ReadOnlyMode.allowed?(request)
        @app.call(env)
      else
        json = request.path.end_with?(".json") ||
          request.env["HTTP_ACCEPT"].to_s.include?("application/json")
        body = json ? { error: "The site is currently in read-only mode." }.to_json : "The site is currently in read-only mode."
        content_type = json ? "application/json" : "text/plain"

        [403, { "Content-Type" => content_type, "Content-Length" => body.bytesize.to_s }, [body]]
      end
    end
  end
end
