module Crig
  module Client
    # Whether a client can check that the provider accepts its configured
    # credential (upstream `client/verify.rs`). A refused credential is the
    # unified `ProviderError`'s `InvalidAuthentication` verdict, so the
    # interface carries no error type of its own.
    module VerifyClient
      abstract def verify : Nil

      def verify_async : Channel(Crig::Concurrency::Result(Nil))
        Crig::Concurrency.run do
          verify
        end
      end
    end

    module VerifyClientDyn
      abstract def verify : Nil

      def verify_async : Channel(Crig::Concurrency::Result(Nil))
        Crig::Concurrency.run do
          verify
        end
      end
    end
  end
end
