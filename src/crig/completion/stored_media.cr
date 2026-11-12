module Crig
  module Completion
    # The stored spelling of a media value (upstream `completion/message.rs`,
    # #2578): every media enum derives `rename_all = "lowercase"`, so a media
    # type is stored as its variant name lowered — `"png"`, not `"PNG"`.
    #
    # Reading accepts either case. This port wrote the variant's own name before
    # it matched upstream, and a document stored then should still load: the
    # divergence was in what it wrote, not in what it could read.
    module StoredMedia
      extend self

      # The name a media type is stored under.
      def stored(value : ImageMediaType | AudioMediaType | VideoMediaType | DocumentMediaType) : String
        value.to_s.downcase
      end

      # The member `name` states, in either case; nil when it names none.
      def parse(type : T.class, name : String) : T? forall T
        type.each do |member|
          return member if member.to_s.downcase == name.downcase
        end
        nil
      end
    end
  end
end
