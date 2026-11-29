module Businesses
  # The cities the current profile's card bills mention (the PDF's city column), normalized for
  # Descriptor. Learned from the data, so no city list has to be kept in the code.
  module KnownCities
    module_function

    def call
      Transaction.where.not(city: nil).distinct.pluck(:city).map { Descriptor.normalize(_1) }.compact_blank.uniq
    end
  end
end
