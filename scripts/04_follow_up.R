# scripts/04_follow_up.R
# Sensitivity check: were the streams that stopped being surveyed different?
#
# Monitoring has declined over time. If streams were dropped because their
# salmon were declining, the streams still surveyed would make CU trends look
# better than they are. In epidemiology this is loss to follow-up.
#
# Method:
#   - Take streams with at least 5 years of estimates in 1995 to 2009.
#   - "Dropped": no estimates from 2015 onward. "Retained": at least one.
#   - For each stream, fit a simple trend to its 1995 to 2009 estimates.
#   - Compare dropped and retained streams within the same CU (CU fixed
#     effects), for both the early trend and the average abundance.
#
# Input:  data/salmon_app.rds
# Output: data/follow_up.rds
#
# Run from the project root. Takes a few seconds.

library(dplyr)

salmon <- readRDS("data/salmon_app.rds")

counts <- salmon$counts |>
  filter(!is.na(spawners)) |>
  mutate(log_spawners = log(spawners + 1))

early_start <- 1995
early_end   <- 2009
late_start  <- 2015

stream_slopes <- counts |>
  filter(between(year, early_start, early_end)) |>
  group_by(streamid) |>
  filter(n_distinct(year) >= 5) |>
  summarise(slope    = unname(coef(lm(log_spawners ~ year))[2]),
            mean_log = mean(log_spawners),
            .groups  = "drop")

late_ids <- counts |>
  filter(year >= late_start) |>
  distinct(streamid) |>
  pull(streamid)

fu <- stream_slopes |>
  mutate(dropped = !streamid %in% late_ids,
         pct     = 100 * (exp(slope) - 1)) |>
  left_join(select(salmon$streams, streamid, species, cuid), by = "streamid")

# Differences between dropped and retained streams in the same CU
estimate_ci <- function(model) {
  est <- unname(coef(model)[["droppedTRUE"]])
  se  <- sqrt(vcov(model)["droppedTRUE", "droppedTRUE"])
  c(estimate = est, low = est - 1.96 * se, high = est + 1.96 * se)
}
trend_diff <- estimate_ci(lm(pct ~ dropped + factor(cuid), data = fu))
size_ratio <- exp(estimate_ci(lm(mean_log ~ dropped + factor(cuid), data = fu)))

follow_up <- list(
  early_years = c(early_start, early_end),
  late_start  = late_start,
  n_streams   = nrow(fu),
  n_dropped   = sum(fu$dropped),
  trend_diff  = trend_diff,   # percentage points per year, dropped minus retained
  size_ratio  = size_ratio,   # abundance of dropped streams relative to retained
  by_species  = fu |>
    group_by(species) |>
    summarise(streams = n(), pct_dropped = round(100 * mean(dropped)), .groups = "drop")
)

saveRDS(follow_up, "data/follow_up.rds")

# ---- Checks (paste this output) -------------------------------------------
cat("Streams:", follow_up$n_streams, " dropped:", follow_up$n_dropped, "\n")
cat("Early trend, dropped minus retained (percentage points per year):\n")
print(round(trend_diff, 2))
cat("Abundance of dropped streams relative to retained:\n")
print(round(size_ratio, 2))
print(follow_up$by_species)
