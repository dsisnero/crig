require "../../completion"

module Crig
  module Providers
    module Gemini
      # The `AdditionalParams` key a whole Gemini part is kept under when the
      # core message cannot state it (upstream `GEMINI_RAW_CONTENT_KEY`).
      GEMINI_RAW_CONTENT_KEY = "gemini_content"

      # The text-block extras key holding Gemini's own extras for that text,
      # today its `thoughtSignature` (upstream `GEMINI_TEXT_EXTRAS_KEY`). Only
      # the Gemini codecs read it, which keeps a signature with its issuer.
      GEMINI_TEXT_EXTRAS_KEY = "gemini"

      # The field a signature rides under inside those extras.
      THOUGHT_SIGNATURE_KEY = "thoughtSignature"

      # The signature Gemini put on this answer text part, if any (upstream
      # `text_thought_signature`). A signature another service recorded under
      # its own key is not Gemini's to replay.
      def self.text_thought_signature(text : Crig::Completion::Text) : String?
        text_signature_at(text, GEMINI_TEXT_EXTRAS_KEY)
      end

      # Extras recording `signature` for an answer text part under
      # `extras_key` (upstream `text_signature_extras`): the shape a reply's
      # signature is stored in, so a replayed part states it again.
      def self.text_signature_extras(
        extras_key : String,
        signature : String,
      ) : JSON::Any?
        JSON.parse(JSON.build do |json|
          json.object do
            json.field extras_key do
              json.object { json.field THOUGHT_SIGNATURE_KEY, signature }
            end
          end
        end)
      end

      # The signature recorded on `text` under `extras_key`, for the codecs of
      # other Gemini-model services that keep their own key (upstream
      # `text_signature_at`).
      def self.text_signature_at(text : Crig::Completion::Text, extras_key : String) : String?
        text.additional_params.try(&.as_h?).try do |params|
          params[extras_key]?.try(&.as_h?).try { |extras| extras[THOUGHT_SIGNATURE_KEY]?.try(&.as_s?) }
        end
      end
    end
  end
end
