module Crig::Providers::Gemini::Wire
  # Route-sensitive options shared with the separately owned companion SDKs.
  enum GenerationRoute
    Rest
    Vertex
    Grpc
  end
end
