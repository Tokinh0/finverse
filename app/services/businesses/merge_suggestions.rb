module Businesses
  # Businesses that are probably the same place under different names, for the owner to merge
  # or reject. Never merged automatically: a short name like "MERCADO" would swallow half a city.
  #
  # Two businesses are proposed when one's name key equals the other's or is its beginning
  # (card statements cut names at ~20 characters and debit card names end in a city fragment:
  # "PADARIA EXEMPLO L" / "PADARIA EXEMPLO LTDA", "PADARIA EXEMPLO" / "PADARIA EXEMPLO ANAPOL").
  # Not proposed: two different documents (two companies or people), pairs the owner rejected,
  # and prefixes shorter than MIN_PREFIX characters.
  module MergeSuggestions
    MIN_PREFIX = 8
    LIMIT = 50
    Entry = Struct.new(:name_key, :business_id, :alias_key)
    Suggestion = Struct.new(:target, :other, :confidence, :reason, :alias_keys, keyword_init: true)

    module_function

    # @return [Array<Suggestion>] best first; target is the business with more transactions
    def call(limit: LIMIT, counts: Transaction.where.not(business_id: nil).group(:business_id).count)
      pairs = candidate_pairs
      return [] if pairs.empty?

      businesses = Business.where(id: pairs.keys.flatten.uniq).includes(:aliases).index_by(&:id)
      rejected = BusinessMergeRejection.pluck(:key_a, :key_b).to_set
      pairs.filter_map do |(a, b), (confidence, keys)|
        next unless businesses[a] && businesses[b]
        next if rejected.include?(keys.sort) || different_documents?(businesses[a], businesses[b])

        target, other = [ businesses[a], businesses[b] ].sort_by { [ -counts.fetch(_1.id, 0), _1.id ] }
        Suggestion.new(target: target, other: other, confidence: confidence.round(2),
                       reason: confidence == 1.0 ? "same_name" : "name_prefix", alias_keys: keys.sort)
      end.sort_by { [ -_1.confidence, -counts.fetch(_1.target.id, 0) ] }.first(limit)
    end

    def reject(alias_keys)
      BusinessMergeRejection.find_or_create_by!(BusinessMergeRejection.pair(*alias_keys))
    end

    # {[business_a, business_b] => [confidence, [alias key a, alias key b]]}, best per pair.
    def candidate_pairs
      entries = self.entries.sort_by(&:name_key)
      pairs = {}
      entries.each_with_index do |short, i|
        next if short.name_key.size < MIN_PREFIX

        entries[(i + 1)..].each do |long|
          break unless long.name_key.start_with?(short.name_key)
          next if long.business_id == short.business_id

          ids = [ short.business_id, long.business_id ].sort
          confidence = short.name_key.size.to_f / long.name_key.size
          pairs[ids] = [ confidence, [ short.alias_key, long.alias_key ] ] if confidence > pairs.dig(ids, 0).to_f
        end
      end
      pairs
    end

    # Every name a business goes by: its name aliases, plus its own name for document ones.
    def entries
      list = []
      cities = KnownCities.call
      BusinessAlias.includes(:business).find_each do |business_alias|
        name_key = if business_alias.from_name?
                     business_alias.key.delete_prefix("name:")
        else
                     Descriptor.key(business_alias.business.name, cities: cities)
        end
        list << Entry.new(name_key, business_alias.business_id, business_alias.key) if name_key
      end
      list
    end

    def different_documents?(a, b)
      documents = ->(business) { business.aliases.reject(&:from_name?).map(&:key) }
      documents.(a).any? && documents.(b).any? && (documents.(a) & documents.(b)).empty?
    end
  end
end
