require "json"
require "file"

module Crig
  module Providers
    module Internal
      module Auth
        # Device-flow helpers the native ChatGPT and Copilot authenticators share
        # (pinned `providers/internal/auth/device.rs`): the prompt fallback, the
        # on-disk JSON record cache and the token expiry check.
        module Device
          # Invoke the provider's callback when one is registered, else report
          # `fallback_message` (upstream `emit_device_code_prompt`).
          def self.emit_prompt(callback : Proc(DeviceCodePrompt, Nil)?, prompt : DeviceCodePrompt, fallback_message : String) : Nil
            if callback
              callback.call(prompt)
            else
              puts fallback_message
            end
          end

          # Create `path`'s parent directory, when it has one.
          def self.ensure_parent_dir(path : String) : Nil
            if parent = File.dirname(path)
              Dir.mkdir_p(parent) unless parent.empty? || parent == "."
            end
          end

          # Whether `expires_at` is past, treating the token as expired
          # `skew_seconds` before its stated expiry. A record with no expiry is
          # expired (upstream `token_expired`).
          def self.token_expired?(expires_at : Int64?, skew_seconds : Int64) : Bool
            return true if expires_at.nil?

            Time.utc.to_unix >= expires_at - skew_seconds
          end

          # A JSON record read from `path`, or `T.new` when no path is configured
          # or the file does not exist (upstream `read_json_record`).
          def self.read_json_record(path : String?, type : T.class) : T forall T
            return type.new unless path
            return type.new unless File.exists?(path)

            type.from_json(File.read(path))
          rescue JSON::ParseException
            raise AuthError.new("the cached auth record is not JSON")
          end

          # Write `record` to `path` as JSON, creating its directory. A no-op when
          # no path is configured (upstream `write_json_record`).
          def self.write_json_record(path : String?, record) : Nil
            return unless path

            ensure_parent_dir(path)
            File.write(path, record.to_json)
          end
        end
      end
    end
  end
end
