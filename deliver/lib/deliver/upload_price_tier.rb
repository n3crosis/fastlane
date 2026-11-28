require_relative 'options'
require 'spaceship'
require 'bigdecimal'
require 'date'

module Deliver
  # Set pricing independently of App Store country availability.
  class UploadPriceTier
    def upload(options)
      prepare(options)&.call
    end

    # Resolve pricing before deliver changes versions or metadata. The returned
    # operation is invoked only after those steps succeed.
    def prepare(options)
      # Standalone callers may pass a Hash instead of a validated deliver configuration.
      if options.kind_of?(Hash)
        Options.pricing_options.each { |item| item.verify!(item.auto_convert_value(options[item.key])) }
      end
      selectors = [:price_tier, :price, :price_point_id].select { |key| options[key] }
      UI.user_error!("#{selectors.join(' and ')} cannot be used together") if selectors.size > 1
      start_date = options[:price_start_date]
      end_date = options[:price_end_date]
      dated = start_date || end_date
      if selectors.empty?
        UI.user_error!("Pricing dates require price_tier: 0, price, or price_point_id") if dated
        UI.user_error!("price_base_territory requires price_tier: 0, price, or price_point_id") if options[:price_base_territory]
        return
      end
      validate_dates!(start_date, end_date) if dated
      app = Deliver.cache[:app]
      base, prices = read_schedule(app)
      territory_id = base_territory_id(options, base, prices)
      point = price_point(app, options, territory_id)
      base_prices = prices.select { |price| price.territory.id == territory_id }
      current = current_price(base_prices)
      if dated && current.nil?
        UI.user_error!("Set an initial price before scheduling a change")
      end

      if unchanged?(base_prices, current, point.id, start_date, end_date)
        UI.success("App price unchanged (price point #{point.id})")
        return
      end

      if current&.end_date
        UI.user_error!("The base territory has a scheduled price change. Manage this schedule in App Store Connect")
      end

      before = schedule_snapshot(base, prices)
      preserved = prices.reject { |price| price == current }.map(&:id)
      return lambda do
        # Uploading screenshots can take minutes. Check the schedule again
        # before replacing it, without repeating the price-point lookup.
        unless schedule_snapshot(*read_schedule(app)) == before
          UI.user_error!("The app price schedule changed during the upload. Check App Store Connect before retrying")
        end
        validate_dates!(start_date, end_date) if dated
        schedule_options = if dated
                             {
                               start_date: start_date, end_date: end_date,
                               previous_price_point_id: current.app_price_point.id, previous_start_date: current.start_date
                             }
                           else
                             {}
                           end
        Spaceship::ConnectAPI::AppPriceSchedule.create(
          app_id: app.id, base_territory_id: territory_id, price_point_id: point.id, preserved_price_ids: preserved, **schedule_options
        )
        UI.success("Successfully updated the app price schedule")
      end
    end

    private

    def read_schedule(app)
      schedule = app.fetch_app_price_schedule
      [schedule&.base_territory&.id, schedule ? schedule.get_manual_prices : []]
    end

    def schedule_snapshot(base, prices)
      [base, prices.to_h { |p| [p.id, [p.territory&.id, p.app_price_point&.id, p.start_date, p.end_date]] }]
    end

    def base_territory_id(options, existing, prices)
      if prices.any? { |price| price.id.to_s.empty? || price.territory&.id.to_s.empty? || price.app_price_point&.id.to_s.empty? }
        UI.user_error!("Could not read all existing price relationships; no pricing changes were made")
      end
      if existing.nil? && !prices.empty?
        UI.user_error!("Could not read the existing base territory; no pricing changes were made")
      end
      requested = options[:price_base_territory]
      if existing && requested && existing != requested && !prices.empty?
        UI.user_error!("The app's base territory is #{existing}. Change it in App Store Connect before using #{requested}")
      end
      return requested || existing || "USA"
    end

    def price_point(app, options, territory_id)
      points = app.get_app_price_points(filter: { territory: territory_id })
      if options[:price_point_id]
        point = points.find { |candidate| candidate.id == options[:price_point_id] }
        return point if point
      else
        amount = BigDecimal(options[:price] || "0")
        matches = points.select { |candidate| candidate.customer_price && BigDecimal(candidate.customer_price) == amount }
        UI.user_error!("Multiple price points match #{amount.to_s('F')} in #{territory_id}. Select one with price_point_id") if matches.size > 1
        return matches.first unless matches.empty?
      end
      UI.user_error!("No matching price point for #{options[:price_point_id] || options[:price] || '0'} exists for this app in #{territory_id}")
    end

    def unchanged?(prices, current, point_id, start_date, end_date)
      return false unless current
      return current.app_price_point.id == point_id unless start_date || end_date
      return true if current.app_price_point.id == point_id && current.end_date.nil?

      # An already-active temporary price doesn't tell us what price preceded it.
      return false unless start_date && current.end_date == start_date

      upcoming = prices.select { |price| price.start_date && price.start_date >= start_date }.sort_by(&:start_date)
      return false unless upcoming.size == (end_date ? 2 : 1)

      change, restoration = upcoming
      return false unless change.start_date == start_date && change.end_date == end_date && change.app_price_point.id == point_id
      return true unless end_date

      return restoration.start_date == end_date && restoration.end_date.nil? && restoration.app_price_point.id == current.app_price_point.id
    end

    def validate_dates!(start_date, end_date)
      latest = Time.now.getlocal("+14:00").to_date.iso8601
      if start_date && start_date <= latest
        UI.user_error!("price_start_date must be in the future in every storefront; omit it to start immediately")
      end
      if end_date && end_date <= (start_date || latest)
        UI.user_error!("price_end_date must be after the start date")
      end
    end

    def current_price(base_prices)
      return if base_prices.empty?

      # Apple applies changes at storefront-local times. Only replace a price
      # when it is active regardless of the runner's timezone.
      now = Time.now
      earliest = now.getlocal("-12:00").to_date.iso8601
      latest = now.getlocal("+14:00").to_date.iso8601
      remaining = base_prices.reject { |price| price.end_date && price.end_date <= earliest }
      current, future = remaining.partition { |price| price.start_date.nil? || price.start_date <= earliest }
      if current.size != 1 || (current.first.end_date && current.first.end_date <= latest) ||
         future.any? { |price| price.start_date <= latest || current.first.end_date.nil? || price.start_date < current.first.end_date }
        UI.user_error!("Cannot safely identify the current base territory price. Check the schedule in App Store Connect")
      end
      return current.first
    end
  end
end
