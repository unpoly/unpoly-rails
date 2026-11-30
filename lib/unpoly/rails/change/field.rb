module Unpoly
  module Rails
    class Change

      class Field
        PARAM_PREFIX = '_up_'

        def initialize(name)
          @name = name
        end

        attr_reader :name

        def header_name
          result = name.to_s
          result = result.capitalize
          result = result.gsub(/_(.)/) { "-#{$1.upcase}" }
          result = "X-Up-#{result}"
          result
        end

        def param_name
          "#{PARAM_PREFIX}#{name}"
        end

        def parse(raw)
          raise NotImplementedError
        end

        def stringify(value)
          raise NotImplementedError
        end

        ##
        # A string value without line breaks, serialized as itself.
        #
        # Some of these values are sent in response headers, which cannot contain line breaks.
        class SingleLineString < Field

          def parse(raw)
            if raw.nil?
              nil
            elsif !raw.is_a?(::String)
              # Bots may pass nested param values in params like _up_target.
              # A JSON body may also contain numbers or booleans.
              ::Rails.logger.error('unpoly-rails: Ignoring non-string value in _up param')
              nil
            elsif Util.contains_line_break?(raw)
              # Bots may send line breaks in X-Up headers or _up params.
              # We log instead of raising so they don't flood the app's error notifications.
              ::Rails.logger.error('unpoly-rails: Ignoring line break in X-Up header or _up param')
              nil
            else
              raw
            end
          end

          def stringify(value)
            string = value.to_s

            if Util.contains_line_break?(string)
              # #parse already drops values from the request, so this only raises
              # for a value set by the app, like up.target= or up.cache.clear.
              raise ArgumentError, "#{header_name} must not contain a line break: #{value.inspect}"
            end

            string
          end

        end

        class Boolean < Field

          def parse(raw)
            raw == 'true'
          end

          def stringify(value)
            Util.safe_json_encode(value)
          end

        end

        class Time < Field

          def parse(raw)
            if raw.present?
              ::Time.at(raw.to_i)
            end
            end

          def stringify(value)
            if value
              value.to_i
            end
          end

        end

        class Hash < Field

          def parse(raw)
            if raw.present?
              result = Util.json_decode(raw)
            else
              result = {}
            end

            if result.is_a?(::Hash)
              result = ActiveSupport::HashWithIndifferentAccess.new(result)
            end

            result
          end

          def stringify(value)
            Util.safe_json_encode(value)
          end

        end

        class Array < Field

          def parse(raw)
            if raw.present?
              result = Util.json_decode(raw)
            else
              result = []
            end

            result
          end

          def stringify(value)
            Util.safe_json_encode(value)
          end

        end

      end
    end
  end
end
