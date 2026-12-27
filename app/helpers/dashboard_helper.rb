module DashboardHelper
  # ADR-013: the verb exists only as a lookup over a persisted observation.
  # No row, no chip — this returns nil and the caller renders nothing.
  def observation_reading(observation)
    MarketData::Domain::ObservationAction.reading(observation.observation_type)
  end

  # Percentage points, which is not a percentage: the difference between two
  # returns is stated in points so it is never read as a return of its own.
  def signed_points(points)
    value = points.to_f
    magnitude = "#{number_with_precision(value.abs, precision: 1)} pts"
    return magnitude if comparison_standing(value) == :level

    "#{value.negative? ? "−" : "+"}#{magnitude}"
  end

  # A difference that prints as 0.0 is a tie, whatever sign it carries underneath.
  def comparison_standing(points)
    value = points.to_f.round(1)
    return :level if value.zero?

    value.negative? ? :behind : :ahead
  end

  def comparison_chip(standing, level_label)
    case standing
    when :ahead then [ "bg-positive-bg text-positive-fg", t("portfolios.show.vas_arriba") ]
    when :behind then [ "bg-negative-bg text-negative-fg", t("portfolios.show.vas_abajo") ]
    else [ "bg-bg-muted text-fg-default", level_label ]
    end
  end

  # Maps a points difference onto the same 0-100 track the sentiment cards use.
  # Past this distance more of it stops being informative.
  COMPARISON_TRACK_POINTS = 10

  def comparison_offset(points)
    (50 + (points.to_f.clamp(-COMPARISON_TRACK_POINTS, COMPARISON_TRACK_POINTS) * 5)).round
  end

  # A dot pinned to an edge reports a distance it does not have, so the ends
  # name where the track stops measuring.
  def comparison_track_ends
    [ signed_points(-COMPARISON_TRACK_POINTS), signed_points(COMPARISON_TRACK_POINTS) ]
  end
end
