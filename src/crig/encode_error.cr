require "./provider_error"

module Crig
  # A failure to build a provider request (upstream `error::EncodeError`,
  # #2586): a wire's `encode` raises it, and it converts only into
  # `ProviderError::Request`, so every provider classifies a refused tool
  # choice, content it cannot carry, or an endpoint it does not offer alike.
  #
  # Upstream's is a transparent newtype over the failure; Crystal's message is
  # the request failure's, so the reason a caller logs is unchanged by the
  # wrapping.
  class EncodeError < Exception
    # The unified failure this encode failure becomes: always a request
    # failure.
    getter provider_error : ProviderError

    def initialize(@provider_error : ProviderError)
      super(@provider_error.message)
    end

    # A request that could not be built, for `reason`.
    def self.request(reason : String) : self
      new(ProviderError.request(reason))
    end

    # A request whose option the wire or model cannot honour (upstream
    # `EncodeError::unsupported`, v0.44 #2750): the refusal is the failure's
    # display and it classifies as a request failure.
    def self.unsupported(option : Crig::Completion::Options::UnsupportedOption) : self
      new(ProviderError.unsupported_option(option))
    end

    # A request that could not be built because `reason` failed.
    def self.request(reason : Exception) : self
      new(ProviderError.request(reason))
    end

    # The refused option, when this encode failure is a refusal (upstream
    # `EncodeError::unsupported_option`).
    def unsupported_option : Crig::Completion::Options::UnsupportedOption?
      @provider_error.unsupported_option
    end

    # The request failure this becomes (upstream's
    # `From<EncodeError> for ProviderError`).
    def into_provider_error : ProviderError
      @provider_error
    end
  end
end
