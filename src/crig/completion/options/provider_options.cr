require "json"
require "./options_error"
require "./extension_options"

module Crig
  module Completion
    module Options
      # Typed per-provider request options, one entry per provider key
      # (upstream `ProviderOptions`, v0.44 #2750). Each wire reads only the entry
      # named by its own provider.
      #
      # An entry is an object of sections: `SHARED` (`"*"`) for fields every route
      # of the provider spells the same, and one section per route, named by its
      # API (`"openai.chat"`, `"openai.responses"`). A wire merges `"*"`, then the
      # section of the route it encodes, above the mapped generation options and
      # below `additional_params`. A section for another route is skipped.
      #
      # Equality and the stored form are the entries' sections. A deserialized
      # entry has no typed options behind it, so its fields are sent as written;
      # storing the typed options again restores their refusal check.
      struct ProviderOptions
        # The section every route of a provider reads.
        SHARED = "*"

        # One provider's entry: its sections and the typed options they came from
        # (which answer for refusals), or the error they failed with. Internal: a
        # `new` whose parameter names a private type is not generated, so this
        # stays public and the map it lives in is `protected`.
        struct Entry
          getter sections : Hash(String, JSON::Any)
          getter refusals : (Mapper, Request::CompletionRequest -> Array(Tuple(String, String)))?
          getter failure : OptionsError?

          def initialize(
            @sections : Hash(String, JSON::Any),
            @refusals : (Mapper, Request::CompletionRequest -> Array(Tuple(String, String)))? = nil,
            @failure : OptionsError? = nil,
          )
          end
        end

        @entries : Hash(String, Entry)

        def initialize(*, @entries : Hash(String, Entry) = Hash(String, Entry).new)
        end

        # No entry.
        def self.new : self
          new(entries: Hash(String, Entry).new)
        end

        # Store `options` as their provider's entry, replacing any it had. Options
        # that write no field leave the provider with no entry.
        #
        # It cannot fail: options whose sections are not an object of objects are
        # stored as a failed entry, which fails the encode of a request carrying
        # it, so the error is never dropped.
        def set(options : ExtensionOptions) : self
          sections, error = sections_of(options)
          if error
            return dup_with(options.provider, Entry.new(Hash(String, JSON::Any).new, failure: error))
          end

          put(options.provider, sections) { options }
        end

        # Store `options` as their provider's entry, raising when their sections
        # are not an object of objects.
        def insert(options : ExtensionOptions) : self
          sections, error = sections_of(options)
          raise error if error

          put(options.provider, sections) { options }
        end

        # `self` with `options` as `provider`'s entry: how a third-party provider
        # stores a built-in options type under its own key.
        def with(provider : String, options : ExtensionOptions) : self
          store(provider, options)
        end

        # `options` as `provider`'s entry, raising when their sections are not an
        # object of objects.
        def store(provider : String, options : ExtensionOptions) : self
          sections, error = sections_of(options)
          raise error if error

          put(provider, sections) { options }
        end

        # `provider`'s sections as a wire receives them, when it has an entry.
        def get(provider : String) : Hash(String, JSON::Any)?
          entry = @entries[provider]?
          return unless entry
          # A failed entry has no sections to send.
          return if entry.failure

          entry.sections
        end

        # Remove `provider`'s entry.
        def remove(provider : String) : Nil
          @entries.delete(provider)
        end

        # Whether `provider` has an entry.
        def contains?(provider : String) : Bool
          @entries.has_key?(provider)
        end

        # Whether no provider has an entry.
        def empty? : Bool
          @entries.empty?
        end

        # `self` with each entry of `over` in place of its own for the same
        # provider: an agent's options overlaid with a run's give the run's entry
        # for every provider the run names.
        def overlay(over : self) : self
          merged = @entries.dup
          over.entries.each { |provider, entry| merged[provider] = entry }
          self.class.new(entries: merged)
        end

        # The error of the first entry whose options did not serialize.
        def failure : OptionsError?
          @entries.each_value do |entry|
            failure = entry.failure
            return failure if failure
          end
          nil
        end

        # The refusals of the typed options behind `provider`'s entry.
        def refusals(
          provider : String,
          target : Mapper,
          request : Request::CompletionRequest,
        ) : Array(Tuple(String, String))
          entry = @entries[provider]?
          return [] of Tuple(String, String) unless entry

          entry.refusals.try(&.call(target, request)) || [] of Tuple(String, String)
        end

        # `self` without `field` in the named sections of `provider`'s entry. The
        # merge asks for this when a typed option refuses a field: the field is
        # not sent, though the entry itself is unchanged.
        def without_field(provider : String, sections : Array(String), field : String) : self
          entry = @entries[provider]?
          return self unless entry

          kept = Hash(String, JSON::Any).new
          entry.sections.each do |name, section|
            object = section.as_h?
            next unless object && sections.includes?(name)

            fields = object.reject { |key, _| key == field }
            kept[name] = JSON::Any.new(fields) unless fields.empty?
          end
          dup_with(provider, Entry.new(kept, entry.refusals, entry.failure))
        end

        # Equality is the entries' sections, as upstream states: a deserialized
        # entry equals the one the typed options wrote, and two failed entries are
        # equal when their errors read the same. The refusal closures never
        # compare.
        def ==(other : self) : Bool
          return false unless @entries.size == other.entries.size

          @entries.all? do |provider, entry|
            theirs = other.entries[provider]?
            next false unless theirs

            if failure = entry.failure
              theirs.failure.try { |theirs_failure| theirs_failure.message == failure.message } || false
            else
              theirs.failure.nil? && theirs.sections == entry.sections
            end
          end
        end

        def hash(hasher)
          @entries.keys.sort!.each do |provider|
            provider.hash(hasher)
            entry = @entries[provider]
            (entry.failure.try(&.message) || entry.sections.to_json).hash(hasher)
          end
        end

        # The stored form: one entry per provider, each an object of object
        # sections, sorted by key. A failed entry fails this, so the error is
        # never dropped.
        def to_json(json : JSON::Builder) : Nil
          if error = failure
            raise error
          end
          json.object do
            @entries.keys.sort!.each do |provider|
              sections = @entries[provider].sections
              next if sections.empty?

              json.field provider do
                json.object do
                  sections.keys.sort!.each do |name|
                    section = sections[name]
                    json.field name do
                      section.to_json(json)
                    end
                  end
                end
              end
            end
          end
        end

        # One entry per provider, each an object of object sections. An entry that
        # is not one is refused by name, and an empty one is dropped.
        def self.new(pull : JSON::PullParser) : self
          entries = Hash(String, Entry).new
          pull.read_object do |provider|
            sections = Hash(String, JSON::Any).new
            pull.read_object do |name|
              section = JSON::Any.new(pull)
              object = section.as_h? || raise OptionsError.not_sections(provider)
              sections[name] = JSON::Any.new(object) unless object.empty?
            end
            entries[provider] = Entry.new(sections) unless sections.empty?
          end
          new(entries: entries)
        end

        def self.from_json_value(value : JSON::Any) : self
          new(JSON::PullParser.new(value.to_json))
        end

        protected getter entries : Hash(String, Entry)

        # Store `sections` as `provider`'s entry, with the typed options `typed`
        # makes, or remove the entry when `sections` is empty.
        private def put(provider : String, sections : Hash(String, JSON::Any), & : -> ExtensionOptions) : self
          merged = @entries.dup
          if sections.empty?
            merged.delete(provider)
          else
            options = yield
            merged[provider] = Entry.new(
              sections,
              ->(target : Mapper, request : Request::CompletionRequest) { options.unsupported(target, request) },
            )
          end
          self.class.new(entries: merged)
        end

        private def dup_with(provider : String, entry : Entry) : self
          merged = @entries.dup
          merged[provider] = entry
          self.class.new(entries: merged)
        end

        # `options`' sections without the empty ones, and the error when they are
        # not an object of objects.
        private def sections_of(options : ExtensionOptions) : Tuple(Hash(String, JSON::Any), OptionsError?)
          kept = Hash(String, JSON::Any).new
          options.sections.each do |name, section|
            object = section.as_h?
            return {Hash(String, JSON::Any).new, OptionsError.not_sections(options.provider)} unless object
            next if object.empty?

            kept[name] = JSON::Any.new(object)
          end
          {kept, nil}
        end
      end
    end
  end
end
