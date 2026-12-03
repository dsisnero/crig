require "base64"

module Crig::Providers::Gemini
  struct ImageConfig
    include JSON::Serializable

    @[JSON::Field(key: "aspectRatio")]
    getter aspect_ratio : String?
    @[JSON::Field(key: "imageSize")]
    getter image_size : String?

    def initialize(@aspect_ratio : String? = nil, @image_size : String? = nil)
    end

    # `aspectRatio`, such as `"16:9"`.
    def aspect_ratio(aspect_ratio : String) : self
      self.class.new(aspect_ratio, @image_size)
    end

    # `imageSize`, such as `"2K"`.
    def image_size(image_size : String) : self
      self.class.new(@aspect_ratio, image_size)
    end
  end
end
