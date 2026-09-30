module Crig
  module Providers
    module OpenRouter
      struct ResponseImage
        getter url : String
        getter detail : Crig::Completion::ImageDetail?

        def initialize(@url : String, @detail : Crig::Completion::ImageDetail? = nil)
        end

        def self.from_json_value(value : JSON::Any) : self
          image_url = value["image_url"]
          new(
            image_url["url"].as_s,
            image_url["detail"]?.try(&.as_s?).try { |detail| Crig::Completion::ImageDetail.parse?(detail.capitalize) },
          )
        end

        def to_completion_content : Crig::Completion::AssistantContent
          additional_params = JSON.parse(%({"openrouter":{"response_only":true,"source":"assistant.images"}}))
          if @url.starts_with?("data:")
            header, data = @url.split(";base64,", 2)
            mime_type = header.lchop("data:")
            media_type = Crig::Completion::MimeType.image_from_mime_type(mime_type)
            return Crig::Completion::AssistantContent.new(
              Crig::Completion::AssistantContent::Kind::Image,
              image: Crig::Completion::Image.base64(data, media_type, @detail, additional_params),
            )
          end

          Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::Image,
            image: Crig::Completion::Image.url(@url, nil, @detail, additional_params),
          )
        end
      end
    end
  end
end
