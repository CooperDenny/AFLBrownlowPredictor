# Two checks on the Brownlow model that the yearly reports don't make:
#   1. Does it beat simply giving 3-2-1 to the players the coaches rated highest?
#   2. Given its predictions, how likely was each player to win the medal?
#
# Each season is predicted with the model its report used, trained only on earlier seasons, and read from
# the data file that report used. 2018-2022 had no report, so they are back-tests of the 2023 model.
#
# Run from the repository root:  Rscript analysis/baseline_and_win_chances.R   (about two minutes)
# Writes analysis/results.json.

suppressMessages({library(dplyr); library(ordinal); library(parallel)})
CORES <- max(1, min(4, detectCores()))
SIMS  <- 20000

# ---- Data: the same derived variables as the reports ------------------------------------------------

prepare <- function(path) {
  d <- read.csv(path) %>% mutate(
    Player = paste(First.Name, Surname), Coaches = as.numeric(Coaches.Votes),
    Involvements.No.Scores.Or.Assists = Score.Involvements - Goals - Behinds - Goal.Assists,
    Hitouts.No.Advantage = Hitouts - Hitouts.To.Advantage,
    Outside.50.Ground.Ball.Gets = Ground.Ball.Gets - F50.Ground.Ball.Gets,
    Contest.Offence.One.On.Ones.Not.Won = Contest.Offence.One.On.Ones - Contest.Offence.Wins,
    Contest.Defense.One.On.Ones.Not.Lost = Contest.Defense.One.On.Ones - Contest.Defense.Losses,
    Ineffective.Kicks = Kicks - Effective.Kicks, Ineffective.Handballs = Handballs - Effective.Handballs,
    Shots.No.Score = Shots.At.Goal - Goals - Behinds,
    Forward.Half.Pressure.Acts = Pressure.Acts - Defensive.Half.Pressure.Acts,
    Kick.Ins.Not.Play.On = Kick.Ins - Kick.Ins.Play.On,
    Contested.Possessions.No.Mark = Contested.Possessions - Contested.Marks,
    Uncontested.Possessions.No.Mark = Uncontested.Possessions - Uncontested.Marks,
    Intercepts.No.Mark = Intercepts - Intercept.Marks, Tackles.Outside.50 = Tackles - Tackles.Inside.50)
  totals <- d %>% group_by(Player.ID, Year) %>%
    summarise(b = sum(Brownlow.Votes), c = sum(Coaches), .groups = "drop")
  previous <- totals %>% transmute(Player.ID, Year = Year + 1, Brownlow.Votes.Previous.Season = b, Coaches.Votes.Previous.Season = c)
  best <- bind_rows(lapply(min(d$Year):max(d$Year), function(y) totals %>% filter(Year <= y) %>% group_by(Player.ID) %>%
    summarise(Max.Brownlow.Votes.Season = max(b), Max.Coaches.Votes.Season = max(c), Year = y + 1)))
  history <- c("Brownlow.Votes.Previous.Season", "Coaches.Votes.Previous.Season", "Max.Brownlow.Votes.Season", "Max.Coaches.Votes.Season")
  d %>% left_join(previous, c("Player.ID", "Year")) %>% left_join(best, c("Player.ID", "Year")) %>%
    mutate(across(all_of(history), function(x) coalesce(as.numeric(x), 0)))
}

STATS <- c("Goals", "Behinds", "Effective.Kicks", "Effective.Handballs", "Ineffective.Kicks", "Ineffective.Handballs", "Bounces",
  "Tackles.Inside.50", "Tackles.Outside.50", "Contested.Possessions.No.Mark", "Uncontested.Possessions.No.Mark", "Inside.50s",
  "Marks.Inside.50", "Contested.Marks", "Uncontested.Marks", "One.Percenters", "Clangers", "Frees.For", "Frees.Against",
  "Rebound.50s", "Goal.Assists", "Rating.Points", "Turnovers", "Intercepts.No.Mark", "Involvements.No.Scores.Or.Assists",
  "Metres.Gained", "Centre.Clearances", "Stoppage.Clearances", "Marks.On.Lead", "Intercept.Marks", "Outside.50.Ground.Ball.Gets",
  "F50.Ground.Ball.Gets", "Score.Launches", "Forward.Half.Pressure.Acts", "Defensive.Half.Pressure.Acts", "Spoils",
  "Contest.Offence.One.On.Ones.Not.Won", "Contest.Offence.Wins", "Contest.Defense.One.On.Ones.Not.Lost", "Contest.Defense.Losses",
  "Shots.No.Score", "Time.On.Ground.Percentage", "Team.Goals", "Team.Behinds", "Opponent.Goals", "Opponent.Behinds",
  "Kick.Ins.Not.Play.On", "Kick.Ins.Play.On", "Hitouts.To.Advantage", "Hitouts.No.Advantage", "Max.Brownlow.Votes.Season",
  "Brownlow.Votes.Previous.Season", "Max.Coaches.Votes.Season", "Coaches.Votes.Previous.Season")
KICK_INS  <- c("Kick.Ins.Not.Play.On", "Kick.Ins.Play.On")                       # not recorded before 2019
POSITIONS <- c("KEY_DEFENDER", "KEY_FORWARD", "MEDIUM_DEFENDER", "RUCK", "MEDIUM_FORWARD", "MIDFIELDER", "MIDFIELDER_FORWARD")

# ---- The model: expected votes for every player-game of one unseen season ----------------------------

predict_season <- function(d, season, position) {
  train <- d$Year < season; test <- d$Year == season
  stats <- if (season <= 2019) setdiff(STATS, KICK_INS) else STATS
  X <- as.matrix(d[, stats])
  centre <- colMeans(X[train, ]); spread <- apply(X[train, ], 2, sd)
  raw <- X[, "Coaches.Votes.Previous.Season"]
  X <- scale(X, centre, spread)
  # The reports leave this one column unscaled when training but scale it when testing. Kept here so the
  # predictions are the published ones; scaling it in both barely moves the results.
  X[train, "Coaches.Votes.Previous.Season"] <- raw[train]
  dummies <- cbind(W = d$Team.Result == "W", L = d$Team.Result == "L", sapply(1:10, function(k) d$Coaches == k))
  if (position) dummies <- cbind(dummies, sapply(POSITIONS, function(p) d$Position == p))
  X <- cbind(X, dummies * 1); colnames(X) <- paste0("x", seq_len(ncol(X)))
  fit <- clm(y ~ ., data = data.frame(y = factor(d$Brownlow.Votes[train]), X[train, ]))
  eta <- drop(X[test, ] %*% fit$beta)
  at_most <- sapply(fit$alpha, function(a) plogis(a - eta))                      # P(votes <= 0, 1, 2)
  d[test, c("Year", "Game.ID", "Player.ID", "Player", "Team.Name", "Coaches", "Rating.Points", "Brownlow.Votes")] %>%
    mutate(Expected = 3 - rowSums(at_most))
}

# 3-2-1 to the top three scores in each game
allocate <- function(score, game) ave(score, game, FUN = function(s) pmax(0, 4 - rank(-s, ties.method = "first")))

files <- c("2023/brownlow_data.csv", "2024/brownlow_data_2024.csv", "2025/brownlow_data_2025.csv", "2026/brownlow_data_2026.csv")
data  <- mclapply(files, prepare, mc.cores = CORES)
file_for <- function(season) max(1, season - 2022)
p <- bind_rows(mclapply(2018:2026, function(y) predict_season(data[[file_for(y)]], y, position = y >= 2024),
                        mc.cores = CORES, mc.preschedule = FALSE))
p$model   <- allocate(p$Expected, p$Game.ID)
p$coaches <- allocate(p$Coaches + p$Rating.Points / 1000, p$Game.ID)             # ties go to the higher rating points
p$rating  <- allocate(p$Rating.Points, p$Game.ID)                                # one statistic, no model

# ---- 1. The model against the coaches' votes ---------------------------------------------------------

compare <- function(d, method) {
  hits <- d %>% filter(Brownlow.Votes == 3)
  # as in the reports: players who polled, or were predicted to
  tally <- d %>% group_by(Player.ID) %>% summarise(x = sum(.data[[method]]), a = sum(Brownlow.Votes)) %>% filter(x + a > 0)
  x <- tally$x
  list(hits = sum(hits[[method]] == 3), games = nrow(hits), mae = round(mean(abs(x - tally$a)), 3), r = round(cor(x, tally$a), 3),
       winner_rank = rank(-x, ties.method = "min")[which.max(tally$a)])
}
seasons  <- split(p, p$Year)
baseline <- lapply(seasons, function(d) list(model = compare(d, "model"), coaches = compare(d, "coaches"), rating = compare(d, "rating")))

set.seed(1)
threes <- p %>% filter(Brownlow.Votes == 3)
lead   <- (threes$model == 3) - (threes$coaches == 3)
boot   <- replicate(10000, mean(sample(lead, replace = TRUE)))
overall <- list(games = nrow(threes), model = mean(threes$model == 3), coaches = mean(threes$coaches == 3),
                lead = mean(lead), lead_low = quantile(boot, .025, names = FALSE), lead_high = quantile(boot, .975, names = FALSE))

# ---- 2. Win chances ----------------------------------------------------------------------------------
# Each simulated game draws the 3, then the 2, then the 1, with chances proportional to Expected^b. Each player
# also gets a season-long lift or drop (sd tau), because umpires can like or overlook someone all year. For every
# season, b and tau are chosen on earlier seasons only.

q     <- p %>% group_by(Game.ID) %>% filter(sum(Brownlow.Votes) > 0) %>% ungroup()
games <- split(seq_len(nrow(q)), q$Game.ID)
year  <- q$Year[sapply(games, `[`, 1)]
logE  <- log(q$Expected)
order321 <- t(sapply(games, function(i) i[match(3:1, q$Brownlow.Votes[i])]))
complete <- !is.na(rowSums(order321))

fit_b <- function(years) optimize(function(b) {
  w <- exp(b * logE); ll <- 0
  for (g in which(year %in% years & complete)) { left <- sum(w[games[[g]]]); for (k in order321[g, ]) { ll <- ll + log(w[k] / left); left <- left - w[k] } }
  ll }, c(.5, 2.5), maximum = TRUE)$maximum

simulate <- function(season, b, tau, n) {
  set.seed(season)
  ids <- unique(q$Player.ID[q$Year == season])
  lift <- matrix(rnorm(length(ids) * n, 0, tau), n); votes <- matrix(0L, n, length(ids), dimnames = list(NULL, ids))
  for (i in games[year == season]) {
    who <- match(q$Player.ID[i], ids)
    s <- sweep(lift[, who], 2, b * logE[i], `+`) - log(-log(matrix(runif(n * length(i)), n)))
    for (v in 3:1) { m <- max.col(s, "first"); cell <- cbind(seq_len(n), who[m]); votes[cell] <- votes[cell] + v; s[cbind(seq_len(n), m)] <- -Inf }
  }
  votes
}
actual <- function(season, ids) { t <- tapply(q$Brownlow.Votes[q$Year == season], q$Player.ID[q$Year == season], sum); as.numeric(t[ids]) }
fit_score <- function(season, b, tau) {
  v <- simulate(season, b, tau, 1000); a <- actual(season, colnames(v)); k <- which(colMeans(v) >= 6)
  mean(sapply(k, function(j) log(mean(dnorm(v[, j], a[j], .7)) + 1e-5)))
}

targets <- 2021:2026; TAUS <- seq(0, .8, .2)
bs   <- unlist(mclapply(targets, function(y) fit_b(2018:(y - 1)), mc.cores = CORES))
grid <- bind_rows(lapply(seq_along(targets), function(i) expand.grid(target = targets[i], past = 2018:(targets[i] - 1), tau = TAUS, b = bs[i])))
grid$score <- unlist(mclapply(seq_len(nrow(grid)), function(i) fit_score(grid$past[i], grid$b[i], grid$tau[i]), mc.cores = CORES, mc.preschedule = FALSE))
chosen <- grid %>% group_by(target, tau, b) %>% summarise(score = mean(score), .groups = "drop") %>% group_by(target) %>% slice_max(score, n = 1, with_ties = FALSE) %>% ungroup()

outcomes <- bind_rows(mclapply(seq_along(targets), function(i) {
  y <- targets[i]; set <- chosen[chosen$target == y, ]; v <- simulate(y, set$b, set$tau, SIMS)
  first <- v == do.call(pmax, as.data.frame(v)); range <- apply(v, 2, quantile, c(.05, .1, .9, .95))
  info <- q[q$Year == y, ]; info <- info[match(colnames(v), info$Player.ID), ]
  data.frame(season = y, b = set$b, tau = set$tau, player = info$Player, team = info$Team.Name, chance = colMeans(first / rowSums(first)),
             expected = colMeans(v), low = range[1, ], low80 = range[2, ], high80 = range[3, ], high = range[4, ], actual = actual(y, colnames(v)))
}, mc.cores = 2))
contenders <- outcomes %>% filter(expected >= 6)
coverage <- list(players = nrow(contenders), within80 = mean(contenders$actual >= contenders$low80 & contenders$actual <= contenders$high80),
                 within90 = mean(contenders$actual >= contenders$low & contenders$actual <= contenders$high))
winners <- outcomes %>% group_by(season) %>% slice_max(actual, n = 1) %>% ungroup()
top <- outcomes %>% group_by(season) %>% slice_max(chance, n = 8, with_ties = FALSE) %>% ungroup() %>% union(winners) %>% arrange(season, desc(chance))
tidy <- function(d) d %>% transmute(season, player, team, chance = round(chance, 4), expected = round(expected, 1), low, high, actual)

jsonlite::write_json(list(baseline = baseline, overall = lapply(overall, round, 4), settings = chosen %>% transmute(season = target, b = round(b, 3), tau),
                          coverage = lapply(coverage, round, 4), chances = tidy(top)), "analysis/results.json", auto_unbox = TRUE, pretty = TRUE)
print(t(sapply(baseline, function(s) c(unlist(s$model), coaches = unlist(s$coaches), rating = s$rating$hits))))
str(overall); print(chosen); str(coverage); print(as.data.frame(tidy(top)), row.names = FALSE)
