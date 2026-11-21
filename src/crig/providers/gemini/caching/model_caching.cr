require "../../../driver/model"
require "../completion"
require "../config"
require "./cache_book"
require "./caching_transport"

module Crig
  module Driver
    # The caching entry point of a Gemini completion model (upstream
    # `client/gemini_caching.rs`'s `impl<T> Model<GenerateContent, T>`): the
    # same wire over a transport that reads, creates and retires explicit caches
    # as a `CacheBook` decides.
    #
    # Upstream defines `caching(&book)` only on `Model<GenerateContent, T>`. The
    # port's `Driver::Model` is one class for every wire, so the bound is the
    # call's: the body reads the wire's provider and thought replay, which only
    # a GenerateContent wire has, so calling it on a model over another wire does
    # not compile — as `verify` and the embedding conveniences already behave.
    class Model(W, T)
      # This model, reading and creating explicit caches as `book` decides.
      # The wire is unchanged — the endpoint, descriptor and decoder are the
      # model's own — and the book's copy keeps this model's decisions.
      def caching(
        book : Crig::Providers::Gemini::Caching::CacheBook,
      ) : Model(W, Crig::Providers::Gemini::Caching::Transport(T))
        Model.new(
          @wire,
          Crig::Providers::Gemini::Caching::Transport.new(
            @transport,
            @wire.provider,
            book,
            @wire.thought_replay,
          ),
        )
      end
    end
  end
end
