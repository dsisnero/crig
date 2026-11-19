require "./effect_family"
require "./handler_descriptor"
require "./handler_key"
require "./row_diff"
require "./row_gap"

module Crig
  module Effect
    # The handler keys a dispatch requires and the family it needs each as,
    # ordered by key (upstream `effect::EffectRow`, #2538). It is a requirement,
    # not a registry: `#is_subset_of` checks it against the handlers a runtime
    # actually has, and `#diff` says how two rows differ.
    #
    # Crystal's `Hash` iterates in insertion order, so the row keeps one sorted
    # view on the way out instead — upstream's row is a `BTreeMap`, and its
    # serialization, key order and diff order are all key order.
    struct EffectRow
      @entries : Hash(HandlerKey, EffectFamily)

      def initialize(@entries : Hash(HandlerKey, EffectFamily) = Hash(HandlerKey, EffectFamily).new)
      end

      # A row over `entries`, last of a repeated key winning.
      def self.of(entries : Enumerable(Tuple(HandlerKey, EffectFamily))) : self
        row = new
        entries.each { |(key, family)| row.insert(key, family) }
        row
      end

      # Name `key` as `family`; a key already named is re-named. Returns the
      # family it named before, if any.
      def insert(key : HandlerKey, family : EffectFamily) : EffectFamily?
        previous = @entries[key]?
        @entries[key] = family
        previous
      end

      # Name `key` as `family` unless the row already names it.
      def insert_if_absent(key : HandlerKey, family : EffectFamily) : Nil
        @entries[key] = family unless @entries.has_key?(key)
      end

      # Remove `key` from the row; the family it named, if it was there.
      def remove(key : HandlerKey) : EffectFamily?
        @entries.delete(key)
      end

      # The family the row names `key` as.
      def get(key : HandlerKey) : EffectFamily?
        @entries[key]?
      end

      # Whether the row names `key`.
      def contains_key?(key : HandlerKey) : Bool
        @entries.has_key?(key)
      end

      # The keys, in key order.
      def keys : Array(HandlerKey)
        @entries.keys.sort!
      end

      # The entries, in key order.
      def iter : Array(Tuple(HandlerKey, EffectFamily))
        @entries.to_a.sort_by { |(key, _)| key }
      end

      # How many keys the row names.
      def len : Int32
        @entries.size
      end

      # Whether the row names no key.
      def empty? : Bool
        @entries.empty?
      end

      # The first key, in key order, whose family no handler serves — or `nil`
      # when every key is served as the family the row needs. The first
      # descriptor matching a key decides it (upstream `is_subset_of`, spelled
      # `subset_of?` here because ameba's `Naming/PredicateName` refuses an
      # `is_` prefix, as it does for every predicate in this port).
      def subset_of?(handlers : Enumerable(HandlerDescriptor)) : RowGap?
        table = handlers.to_a
        iter.each do |(key, needed)|
          served = table.find { |descriptor| descriptor.key == key }.try(&.family.family)
          return RowGap.new(key, needed, served) unless served == needed
        end
        nil
      end

      # Every difference from `other`: the entries this row names that `other`
      # lacks or names differently, in this row's key order, then the entries
      # `other` has that this one lacks, in `other`'s key order.
      def diff(other : EffectRow) : Array(RowDiff)
        diffs = [] of RowDiff
        iter.each do |(key, family)|
          case theirs = other.get(key)
          when nil
            diffs << RowDiff.missing(key, family)
          else
            diffs << RowDiff.family(key, family, theirs) unless theirs == family
          end
        end
        other.iter.each do |(key, family)|
          diffs << RowDiff.extra(key, family) unless contains_key?(key)
        end
        diffs
      end

      # The row as a map from key to family, in key order (upstream's
      # transparent serialization).
      def to_json(json : JSON::Builder) : Nil
        json.object do
          iter.each { |(key, family)| json.field(key.as_str) { family.to_json(json) } }
        end
      end

      def self.new(pull : JSON::PullParser) : self
        row = new
        pull.read_object do |key|
          row.insert(HandlerKey.from(key), EffectFamily.new(pull))
        end
        row
      end
    end
  end
end
