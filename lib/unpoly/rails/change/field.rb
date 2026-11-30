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
            unless value.nil?
              string = value.to_s

              if Util.contains_line_break?(string)
                # #parse already drops values from the request, so this only raises
                # for a value set by the app, like up.target= or up.cache.expire.
                raise ArgumentError, "#{header_name} must not contain a line break: #{value.inspect}"
              end

              string
            end
          end

        end

        ##
        # An array of strings, separated by a space character.
        class SeparatedValues < Field

          def initialize(name, separator: ' ', default: nil)
            super(name)
            @separator = separator
            @default = default
          end

          def parse(raw)
            if raw
              raw.split(@separator)
            else
              @default&.call
            end
          end

          def stringify(value)
            unless value.nil?
              value.join(@separator)
            end
          end

        end

        ##
        # A date and time value, serialized as the number of seconds since the epoch.
        class Time < Field

          def parse(raw)
            if raw.present?
              ::Time.at(raw.to_i)
            end
          end

          def stringify(value)
            unless value.nil?
              value.to_i
            end
          end

        end

        ##
        # A hash of values, serialized as JSON.
        class Hash < Field

          def initialize(name, default: nil)
            super(name)
            @default = default
          end

          def parse(raw)
            result = Util.guard_json_decode(raw, &@default)

            # A client might have sent valid JSON but not a JSON object.
            # E.g. an array, number or string.
            unless result.is_a?(::Hash)
              if raw.present?
                ::Rails.logger.error('unpoly-rails: Unexpected JSON value in X-Up header')
              end

              result = {}
            end

            ActiveSupport::HashWithIndifferentAccess.new(result)
          end

          def stringify(value)
            unless value.nil?
              Util.safe_json_encode(value)
            end
          end

        end

        ##
        # An array of values, serialized as JSON.
        class Array < Field

          def initialize(name, default: nil)
            super(name)
            @default = default
          end

          def parse(raw)
            Util.guard_json_decode(raw, &@default)
          end

          def stringify(value)
            unless value.nil?
              Util.safe_json_encode(value)
            end
          end

        end

      end
    end
  end
end
