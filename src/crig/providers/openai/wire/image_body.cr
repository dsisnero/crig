module Crig
  module Providers
    module OpenAI
      module Wire
        # Paired request and response formats for image generation (upstream
        # `ImageBody`): each dialect's endpoint names its own body, and the
        # reply shape follows from it.
        enum ImageBody
          # `{model, prompt, size}`, answered with `data[].b64_json`.
          OpenAi
          # xAI: `{model, prompt, response_format, aspect_ratio}` and no
          # `size`, answered with `data[].b64_json` and no `created`.
          Xai
          # `{model_name, prompt, height, width}`, answered with
          # `images[].image`.
          Hyperbolic
          # `{model, prompt, width, height}`, answered with base64 strings in
          # `images`.
          Venice
          # `{inputs, parameters: {width, height}}`, answered with raw image
          # bytes. The model is addressed through the URL path.
          HuggingFace
        end
      end
    end
  end
end
