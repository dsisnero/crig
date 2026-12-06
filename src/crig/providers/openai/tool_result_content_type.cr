module Crig::Providers::OpenAI
  # The content kind a Chat tool result part states (`text` or `image_url`),
  # written where the Chat encoder builds the part.
  enum ToolResultContentType
    Text
    ImageUrl

    def to_wire : String
      case self
      in Text     then "text"
      in ImageUrl then "image_url"
      end
    end
  end
end
