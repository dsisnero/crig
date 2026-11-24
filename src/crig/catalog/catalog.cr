require "json"
require "./catalog_error"
require "./model_spec"
require "./row"
require "../providers/registry/provider_id"
require "../providers/registry/format"
require "../operation/priced"

module Crig
  module Catalog
    # The models.dev provider keys whose rig vendor name differs. Any other key
    # is read as a rig vendor name.
    KEYS = [
      {"azure", "azure.openai"},
      {"google", "gcp.gemini"},
      {"google-vertex", "vertexai"},
      {"amazon-bedrock", "aws_bedrock"},
      {"togetherai", "together"},
      {"moonshotai", "moonshot"},
      {"xiaomi", "xiaomimimo"},
      {"ollama-cloud", "ollama"},
      {"github-copilot", "copilot"},
    ]

    # The checked-in catalog data, embedded at compile time (upstream's
    # `include_str!("models.json")`). It is data, not code: a spec proves it
    # parses, and `spec/crig/catalog/models_json_spec.cr` records how it is
    # re-synced from the pin. Never hand-edit it.
    BUILTIN = {{ read_file("#{__DIR__}/models.json") }}

    # Model facts by provider and model id (upstream `catalog::Catalog`), sorted
    # by vendor and then id. The built-in catalog is data; a harness can read an
    # override file in the same shape and lay it over the built-in one with
    # `#merge`.
    # The completion fold prices a reply's usage with this catalog: the fold
    # cannot require the catalog without pulling the provider tree in ahead of
    # the client capability modules, so the catalog installs its lookup here
    # instead (`Priced` names the providers it does not bill).
    Crig::Operation::Priced.catalog_cost = ->(provider : String, model : String, usage : Crig::Completion::Usage) do
      spec = Catalog.lookup(provider, model) || Catalog.lookup_snapshot(provider, model)
      spec.try(&.pricing).try(&.cost(usage))
    end

    struct Catalog
      include Enumerable(ModelSpec)

      # One model: its spec, and the row it was built from, which `#merge` lays
      # an override on.
      struct Entry
        getter row : Row
        getter spec : ModelSpec

        def initialize(@row : Row, @spec : ModelSpec)
        end
      end

      # The built-in catalog, built once on first use. Upstream holds it in a
      # `OnceLock`; a struct cannot memoize itself, so the class variable does.
      @@builtin : Catalog?

      protected getter entries : Array(Entry)

      def initialize(@entries : Array(Entry) = [] of Entry)
      end

      # The catalog this build ships.
      def self.builtin : Catalog
        @@builtin ||= begin
          from_json(BUILTIN)
        rescue CatalogError
          # The data is checked in, and a spec proves it parses; upstream's
          # `unwrap_or_default` states the same fallback.
          new
        end
      end

      # The model `provider` serves as `model`, by exact id. Any selection of a
      # vendor finds that vendor's models.
      def get(provider : Providers::Registry::ProviderId, model : String) : ModelSpec?
        exact(provider.vendor, model)
      end

      # The model a reference names: `vendor/model`
      # (`anthropic/claude-opus-5-5`, `openrouter/anthropic/claude-sonnet-4.5`)
      # or `vendor[/format]:model` as `ProviderRef` spells it. The second form
      # applies when the text before the first `:` is a vendor or a
      # `vendor/format` pair, so a model id holding a `:` (`ollama/qwen3:4b`)
      # still reads as the first.
      def resolve(reference : String) : ModelSpec?
        split = Catalog.split_reference(reference)
        return unless split

        exact(split[0], split[1])
      end

      # Every model, by vendor then id.
      def each(& : ModelSpec ->) : Nil
        @entries.each { |entry| yield entry.spec }
      end

      # This catalog with `overrides` laid over it. A model in both keeps every
      # field the override leaves out; a model only in `overrides` is added.
      def merge(overrides : Catalog) : Catalog
        merged = Catalog.new(@entries.dup)
        overrides.entries.each do |entry|
          merged.put(entry.spec.provider, entry.spec.id, entry.row)
        end
        merged
      end

      # The model `provider` serves as `model`, as the encoders look it up: by
      # exact id or, failing that, without a dated snapshot suffix (`-20251001`,
      # `-2025-08-07`), so `claude-sonnet-4-5-20250929` finds
      # `claude-sonnet-4-5`. `#get` matches the exact id only.
      def find(provider : Providers::Registry::ProviderId, model : String) : ModelSpec?
        find_vendor(provider.vendor, model)
      end

      # `#find` by vendor name. Public where upstream is `pub(crate)`: Crystal
      # has no crate-wide visibility.
      def find_vendor(vendor : String, model : String) : ModelSpec?
        found = exact(vendor, model)
        return found if found

        dated = Catalog.undated(model)
        return unless dated

        exact(vendor, dated)
      end

      # The model the built-in catalog files `vendor` under `model`, as the
      # encoders look models up (`#find`).
      def self.lookup(vendor : String, model : String) : ModelSpec?
        builtin.find_vendor(vendor, model)
      end

      # The model of the built-in catalog `vendor` serves as `model`, or as a
      # snapshot of it: a listed id followed by `-20` and anything
      # (`claude-opus-4-1-20250805`, `claude-opus-5-5-20260601-v1:0`), the
      # longest such id.
      def self.lookup_snapshot(vendor : String, model : String) : ModelSpec?
        catalog = builtin
        found = catalog.exact(vendor, model)
        return found if found

        snapshot = nil
        offset = 0
        while at = model.index("-20", offset)
          if candidate = catalog.exact(vendor, model[0, at])
            snapshot = candidate
          end
          offset = at + 3
        end
        snapshot
      end

      # Whether `vendor`'s `model` reads images: what its catalog entry lists,
      # or, for a model the catalog does not list, what `rule` (the vendor's
      # naming rule) says of its id. Every wire that filters images reads this,
      # so an id the catalog does not list (a gateway's spelling, another case,
      # a deployment name) keeps its vendor's naming rule.
      def self.reads_images_or(vendor : String, model : String, &rule : String -> Bool) : Bool
        found = lookup(vendor, model)
        found ? found.input.image? : rule.call(model)
      end

      # The rig vendor a models.dev provider key names.
      def self.vendor_of(key : String) : String
        KEYS.each do |(models_dev, vendor)|
          return vendor if models_dev == key
        end
        key
      end

      # `{vendor, model}` from a reference, by the grammar `#resolve` documents.
      def self.split_reference(reference : String) : Tuple(String, String)?
        if colon = reference.index(':')
          selection = reference[0, colon]
          model = reference[(colon + 1)..]
          vendor = if slash = selection.index('/')
                     name = selection[0, slash]
                     name if Providers::Registry::Format.named(selection[(slash + 1)..])
                   else
                     selection
                   end
          if vendor && !vendor.empty?
            return if model.empty?

            return {vendor, model}
          end
        end

        slash = reference.index('/')
        return unless slash

        vendor = reference[0, slash]
        model = reference[(slash + 1)..]
        return if vendor.empty? || model.empty?

        {vendor, model}
      end

      # `model` without a trailing dated snapshot: `-YYYYMMDD` or `-YYYY-MM-DD`.
      def self.undated(model : String) : String?
        parts = model.split('-')
        return if parts.size < 2

        last = parts[-1]
        if date_part?(last, 8)
          return parts[0..-2].join('-')
        end
        return if parts.size < 4

        month = parts[-2]
        year = parts[-3]
        return unless date_part?(year, 4) && date_part?(month, 2) && date_part?(last, 2)

        parts[0..-4].join('-')
      end

      # Read a models.dev-style catalog: an object of provider keys, each with a
      # `models` object keyed by model id. A provider key is a models.dev key
      # (`google`, `amazon-bedrock`) or a rig vendor name (`gcp.gemini`); a key
      # that is neither is skipped, so models.dev's own `api.json` reads whole.
      # Rig's hand-entered facts go under each row's `rig` object.
      def self.from_json(text : String) : Catalog
        sections = JSON.parse(text).as_h? || raise CatalogError.malformed("the text is an object of provider keys")
        catalog = new
        sections.keys.sort!.each do |key|
          section = sections[key].as_h? || raise CatalogError.malformed("`#{key}` is an object")
          decoded = [] of Tuple(String, Row)
          if listed = section["models"]?
            models = listed.as_h? || raise CatalogError.malformed("`#{key}.models` is an object")
            models.keys.sort!.each do |id|
              decoded << {id, Row.from_value(models[id])}
            end
          end

          provider = Providers::Registry::ProviderId.catalog(vendor_of(key))
          next unless provider

          decoded.each { |(id, row)| catalog.put(provider, id, row) }
        end
        catalog
      rescue error : JSON::ParseException
        # Every decode failure is a catalog that did not load, as upstream's
        # one `CatalogError` variant states.
        raise CatalogError.malformed(error.message || "invalid JSON")
      end

      # A dated snapshot suffix: `size` ASCII digits.
      private def self.date_part?(text : String, size : Int32) : Bool
        return false unless text.size == size

        text.each_char.all? { |char| char >= '0' && char <= '9' }
      end

      # Where `vendor`'s `model` belongs: the index of its entry, or the index it
      # would be inserted at.
      private def slot(vendor : String, model : String) : Int32
        low = 0
        high = @entries.size
        while low < high
          middle = (low + high) // 2
          entry = @entries[middle]
          order = entry.spec.provider.vendor <=> vendor
          order = entry.spec.id <=> model if order.zero?
          if order < 0
            low = middle + 1
          else
            high = middle
          end
        end
        low
      end

      # The model `vendor` serves as `model`, by exact id.
      protected def exact(vendor : String, model : String) : ModelSpec?
        index = slot(vendor, model)
        return if index >= @entries.size

        entry = @entries[index]
        return unless entry.spec.provider.vendor == vendor && entry.spec.id == model

        entry.spec
      end

      # Add `row` for `provider`'s `id`, laid over any row already there.
      protected def put(provider : Providers::Registry::ProviderId, id : String, row : Row) : Nil
        index = slot(provider.vendor, id)
        if index < @entries.size &&
           @entries[index].spec.provider.vendor == provider.vendor &&
           @entries[index].spec.id == id
          existing = @entries[index]
          merged = existing.row.overlay(row)
          @entries[index] = Entry.new(merged, merged.spec(existing.spec.provider, id))
        else
          @entries.insert(index, Entry.new(row, row.spec(provider, id)))
        end
      end
    end
  end
end
