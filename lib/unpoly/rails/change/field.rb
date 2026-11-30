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
            Util.guard_single_line_string(raw)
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
            if (string = Util.guard_string(raw))
              string.split(@separator)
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
            string = Util.guard_string(raw)

            if string.present?
              ::Time.at(string.to_i)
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

          def parse(raw)
            ActiveSupport::HashWithIndifferentAccess.new(Util.guard_json_decode(raw, ::Hash) || {})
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

          def parse(raw)
            Util.guard_json_decode(raw, ::Array) || []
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
