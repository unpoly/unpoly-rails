require 'active_support/core_ext/enumerable'

module Unpoly
  module Rails
    class Util

      # Unpoly writes acronyms in uppercase when they don't start a name,
      # e.g. dismissARIALabel or normalizeURL.
      ACRONYMS = %w[ARIA URL HTML JSON ID].index_by(&:downcase)

      class << self

        # Returns the given value from an X-Up header or _up param if it is a string (or nil).
        # Otherwise logs an error and returns nil, so bots don't flood the app's error notifications.
        def guard_string(raw)
          if raw.nil? || raw.is_a?(::String)
            raw
          else
            # Bots may pass nested param values in params like _up_target.
            # A JSON body may also contain numbers or booleans.
            ::Rails.logger.error('unpoly-rails: Ignoring non-string value in _up param')
            nil
          end
        end

        # Returns the given value from an X-Up header or _up param if it is a string (or nil) without line breaks.
        # Otherwise logs an error and returns nil, so bots don't flood the app's error notifications.
        def guard_single_line_string(raw)
          string = guard_string(raw)

          if string && contains_line_break?(string)
            # Bots may send line breaks in X-Up headers or _up params.
            ::Rails.logger.error('unpoly-rails: Ignoring line break in X-Up header or _up param')
            nil
          else
            string
          end
        end

        # Decodes JSON from an X-Up header or _up param, expecting a value of the given class.
        # Returns nil if the value is absent or malformed.
        def guard_json_decode(raw, expected_class)
          string = guard_string(raw)
          return if string.blank?

          begin
            result = ActiveSupport::JSON.decode(string)
          rescue ActiveSupport::JSON.parse_error
            # We would love to crash here, as it might indicate a bug in the frontend code.
            # Unfortunately security scanners may be spamming malformed JSON in X-Up headers,
            # DOSing us with error notifications.
            ::Rails.logger.error('unpoly-rails: Ignoring malformed JSON in X-Up header or _up param')
            return
          end

          if result.is_a?(expected_class)
            result
          else
            # A client might have sent valid JSON of another type, e.g. a string or number.
            ::Rails.logger.error('unpoly-rails: Ignoring unexpected JSON value in X-Up header or _up param')
            nil
          end
        end

        # We build a lot of JSON that goes into HTTP header.
        # High-ascii characters are not safe to transport over HTTP, but we
        # can use JSON escape sequences (\u0012) to make them low-ascii.
        def safe_json_encode(value)
          json = ActiveSupport::JSON.encode(value)
          escape_non_ascii(json)
        end

        def escape_non_ascii(unicode_string)
          unicode_string.gsub(/[[:^ascii:]]/) { |char| "\\u" + char.ord.to_s(16).rjust(4, "0") }
        end

        # We don't use a regular expression, which would raise for a string with invalid UTF-8.
        def contains_line_break?(string)
          string.include?("\r") || string.include?("\n")
        end

        # Percent-encodes all characters that are not allowed in a URL's #hash (RFC 3986).
        # Existing escape sequences like %20 are kept.
        def escape_url_fragment(fragment)
          fragment.gsub(%r{[^A-Za-z0-9\-._~!$&'()*+,;=:@/?%]}) do |char|
            char.bytes.map { |byte| '%%%02X' % byte }.join
          end
        end

        # Converts a snake_case option name like :on_accepted_reload to Unpoly's
        # camelCase name like "onAcceptedReload". Names that are already camelCased
        # are kept unchanged.
        #
        # We don't use ActiveSupport's #camelize, so the app's inflections don't apply.
        def camelize_option_name(name)
          name.to_s.gsub(/_([a-z\d]+)/) { ACRONYMS[$1] || $1.capitalize }
        end

        def blank?(value)
          value.blank? && value != false
        end

        def present?(value)
          !blank?(value)
        end

        # Rails 7.1+ gives each library its own deprecator, which the engine registers with the app.
        # Rails 7.0 and older only have the global one.
        def deprecator
          @deprecator ||= if ActiveSupport.respond_to?(:deprecator)
            ActiveSupport::Deprecation.new('4.0', 'unpoly-rails')
          else
            ActiveSupport::Deprecation
          end
        end

        def deprecate(message)
          deprecator.warn(message)
        end

      end
    end
  end
end
