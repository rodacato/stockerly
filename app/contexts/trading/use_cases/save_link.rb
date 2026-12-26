module Trading
  module UseCases
    class SaveLink < ApplicationUseCase
      def call(portfolio:, params:)
        attrs = yield validate(Contracts::SaveLinkContract, params)
        asset = Asset.where.not(asset_type: %i[fixed_income index]).find_by(symbol: attrs[:symbol])
        return Failure([ :validation, { symbol: [ :unknown ] } ]) unless asset

        Success(portfolio.saved_links.create_with(title: attrs[:title].presence).find_or_create_by!(asset: asset, url: attrs[:url], quote: attrs[:quote].presence))
      end
    end
  end
end
