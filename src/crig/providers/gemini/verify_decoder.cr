require "json"
require "../../wire"
require "../../wire/decoder"
require "../../wire/flow"
require "../../wire/out"
require "../../wire/wire"
require "../../operation/verify"
require "../../providers/internal/wire"

module Crig
  module Providers
    module Gemini
      # The top-level markers a Gemini model page may carry (upstream
      # `model_listing::MODEL_PAGE_MARKERS`).
      VERIFY_KEY_MARKERS = ["models", "nextPageToken"]

      # A model page, decoded only far enough to prove the shape a recognized
      # frame stated (upstream `ListModelsResponse`): a page whose `models` is
      # not a list is a decode failure, not a valid page.
      private struct VerifyKeyPage
        include JSON::Serializable

        getter models : Array(JSON::Any)?
        @[JSON::Field(key: "nextPageToken")]
        getter next_page_token : String?
      end

      # Verifies a key without normalizing the catalogue (upstream
      # `VerifyKeyDecoder`, #2538): a frame carrying a page marker must decode
      # as a page, any other valid body is skipped as unknown, and a success
      # status verifies even when no recognized page arrived.
      class VerifyKeyDecoder < Crig::Wire::Decoder(
        Crig::Operation::Verify,
        Nil,
        Crig::HttpClient::WireFrame,
        Crig::Wire::Out(
          Crig::Operation::Verify,
          Crig::Wire::Infallible,
          Crig::Operation::Verified,
          Crig::Operation::Whole(Crig::Operation::Verify),
        ),
      )
        def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(Nil)
          Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
            frame.as_str,
            VERIFY_KEY_MARKERS,
          ) do |data|
            VerifyKeyPage.from_json(data)
            nil
          end
        end

        def decode(
          event : Nil,
          writer : Crig::Wire::Out(
            Crig::Operation::Verify,
            Crig::Wire::Infallible,
            Crig::Operation::Verified,
            Crig::Operation::Whole(Crig::Operation::Verify),
          ),
        ) : Crig::Wire::Flow
          writer.end(Crig::Operation::Verified.new)
        end

        # A success status verifies even when no recognized page arrived.
        def eof(
          writer : Crig::Wire::Out(
            Crig::Operation::Verify,
            Crig::Wire::Infallible,
            Crig::Operation::Verified,
            Crig::Operation::Whole(Crig::Operation::Verify),
          ),
        ) : Crig::Wire::Flow
          writer.end(Crig::Operation::Verified.new)
        end
      end
    end
  end
end
