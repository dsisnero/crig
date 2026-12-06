require "json"
require "../../../wire/decoder"
require "../../../wire/flow"
require "../../../wire/out"
require "../../../wire/wire"
require "../cached_content/context_cache"
require "../../internal/wire"
require "../cached_content"

module Crig
  module Providers
    module Gemini
      module Wire
        # How one `cachedContents` body is classified (upstream's `as_page`,
        # `as_acknowledgement` and `as_resource`): a page names
        # `cachedContents`, an acknowledgement is the empty object, and a
        # resource names a cache. A body that is none of the three — malformed
        # JSON included — is corrupt, never an absent cache.
        module CachedContentsBodies
          extend self

          # Classify one reply body: page first, then the empty-object
          # acknowledgement, then the resource.
          def classify(data : String) : Crig::Wire::WireEvent(Crig::Providers::Gemini::CachedContentReply)
            Crig::Providers::Internal::Wire.classify_or(
              data,
              ->(body : String) { page(body) },
              ->(body : String) {
                Crig::Providers::Internal::Wire.classify_or(
                  body,
                  ->(inner : String) { acknowledgement(inner) },
                  ->(inner : String) { resource(inner) },
                )
              },
            )
          end

          # One listing page, or a body that is not one. `cachedContents` is
          # required, which is what tells a page from a resource.
          def page(data : String) : Crig::Wire::WireEvent(Crig::Providers::Gemini::CachedContentReply)
            Crig::Providers::Internal::Wire.classify_untyped_line(data.to_slice) do |json|
              Crig::Providers::Gemini::CachedContentReply.page_value(
                Crig::Providers::Gemini::CachedContentPage.from_json(json),
              )
            end
          end

          # The empty object is a deletion acknowledgement; a body carrying any
          # field is not one (upstream denies unknown fields).
          def acknowledgement(data : String) : Crig::Wire::WireEvent(Crig::Providers::Gemini::CachedContentReply)
            Crig::Providers::Internal::Wire.classify_untyped_line(data.to_slice) do |json|
              object = JSON.parse(json).as_h?
              unless object.try(&.empty?)
                raise JSON::ParseException.new("only an empty object acknowledges", 0, 0)
              end
              Crig::Providers::Gemini::CachedContentReply.acknowledged
            end
          end

          # One cached content, or a body that is not one.
          def resource(data : String) : Crig::Wire::WireEvent(Crig::Providers::Gemini::CachedContentReply)
            Crig::Providers::Internal::Wire.classify_untyped_line(data.to_slice) do |json|
              Crig::Providers::Gemini::CachedContentReply.resource(
                Crig::Providers::Gemini::CachedContent.from_json(json),
              )
            end
          end
        end

        # Decodes one `cachedContents` reply (upstream `CachedContentsDecoder`):
        # the resource, one listing page, or an empty acknowledgement, and a
        # reply with no body at all is an acknowledgement because the status
        # already answered.
        class CachedContentsDecoder < Crig::Wire::Decoder(
          Crig::Providers::Gemini::ContextCache,
          Crig::Providers::Gemini::CachedContentReply,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Providers::Gemini::ContextCache,
            Crig::Wire::Infallible,
            Crig::Providers::Gemini::CachedContentReply,
            Crig::Providers::Gemini::CachedContentFold,
          ),
        )
          def classify(
            frame : Crig::HttpClient::WireFrame,
          ) : Crig::Wire::WireEvent(Crig::Providers::Gemini::CachedContentReply)
            CachedContentsBodies.classify(frame.as_str)
          end

          def decode(
            event : Crig::Providers::Gemini::CachedContentReply,
            writer : Crig::Wire::Out(
              Crig::Providers::Gemini::ContextCache,
              Crig::Wire::Infallible,
              Crig::Providers::Gemini::CachedContentReply,
              Crig::Providers::Gemini::CachedContentFold,
            ),
          ) : Crig::Wire::Flow
            writer.end(event)
          end

          def eof(
            writer : Crig::Wire::Out(
              Crig::Providers::Gemini::ContextCache,
              Crig::Wire::Infallible,
              Crig::Providers::Gemini::CachedContentReply,
              Crig::Providers::Gemini::CachedContentFold,
            ),
          ) : Crig::Wire::Flow
            writer.end(Crig::Providers::Gemini::CachedContentReply.acknowledged)
          end
        end
      end
    end
  end
end
