require "json"

module Crig
  module Providers
    module Internal
      # The OAuth vocabulary both native authenticators share (pinned
      # `providers/internal/auth.rs`): the device-code prompt and its callback,
      # the auth failure type, and the platform config directory.
      #
      # Upstream keeps a browser-WASM fork of the callback type (no `Send +
      # Sync`); v0.44 deleted that fork and Crystal has no such split — a
      # `Proc` carries no thread-safety bound — so one type serves both.
      # Recorded divergence (`plans/v44.md` Phase 8, #2667).
      module Auth
        # Device authorization details surfaced to a provider callback.
        struct DeviceCodePrompt
          getter verification_uri : String
          getter user_code : String

          def initialize(@verification_uri : String, @user_code : String)
          end
        end

        # An OAuth or device-flow failure.
        class AuthError < Exception
          def initialize(message : String)
            super(message)
          end
        end

        # Optional callback invoked when an OAuth device flow needs user action
        # (upstream `DeviceCodeHandler`).
        struct DeviceCodeHandler
          getter callback : Proc(DeviceCodePrompt, Nil)?

          def initialize(@callback : Proc(DeviceCodePrompt, Nil)? = nil)
          end

          # A handler wrapping `block`.
          def self.new(&block : DeviceCodePrompt -> Nil) : self
            new(block)
          end

          # Invoke the callback, when one is registered.
          def call(prompt : DeviceCodePrompt) : Nil
            @callback.try(&.call(prompt))
          end

          def present? : Bool
            !@callback.nil?
          end

          def inspect(io : IO) : Nil
            io << (@callback ? "DeviceCodeHandler(<callback>)" : "DeviceCodeHandler(None)")
          end

          def to_s(io : IO) : Nil
            inspect(io)
          end
        end

        # The platform's config directory for on-disk OAuth and token caches:
        # `APPDATA` on Windows, else `XDG_CONFIG_HOME`, else `~/.config`.
        def self.config_dir : String?
          if dir = ENV["APPDATA"]?
            return dir
          end
          ENV["XDG_CONFIG_HOME"]? || ENV["HOME"]?.try { |home| File.join(home, ".config") }
        end
      end
    end
  end
end

require "./auth/device"
