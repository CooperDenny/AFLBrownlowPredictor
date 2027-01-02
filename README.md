# AFLBrownlowPredictor

An ordinal logistic regression model for predicting AFL Brownlow Medal votes, applied annually since 2023. The model predicts the number of votes (0, 1, 2, or 3) a player receives from the field umpires in each game, based on individual performance statistics, team metrics, and historical recognition data.

Data is compiled from the `fitzRoy` R package, afl.com.au, AFL Tables, and the AFL Coaches Association (AFLCA).

## Results by Year

| Year | MAE | 3-Vote Accuracy | Winner Predicted? | Notable |
| :--- | :-- | :-------------- | :---------------- | :------ |
| [2023](2023/) | 2.165 | 56.52% (117/207) | ✗ Lachie Neale (predicted 3rd) | Top 2 correctly ranked |
| [2024](2024/) | 2.008 | 55.56% (115/207) | ✓ Patrick Cripps (predicted record-breaking tally) | Top 2 correctly ranked; correctly predicted Cripps breaking all-time vote record |
| [2025](2025/) | 2.228 | 58.54% (120/205) | ✗ Matt Rowell (predicted 6th, 25 votes) | Top pick Nick Daicos finished 2nd; correlation 0.885 |
| [2026](2026/) | 1.785 | 71.50% (148/207) | ✓ Nick Daicos (predicted 50, polled a record 47) | Predictions published before the count; correlation 0.944 |

MAE is calculated on the subset of players who predicted to poll votes and/or actually polled votes, excluding players who were correctly predicted to poll 0 (to avoid inflating accuracy).

## Model Improvements Over Time

**2023 → 2024:** Added a `Position` variable sourced from the AFL website. This was aimed at a systematic bias in 2023 where ruckmen (Rowan Marshall, Max Gawn, Tim English) had significantly inflated predicted votes — the Brownlow is predominantly a midfielder award, and the model needed to account for positional context. It lowers the leading ruckmen slightly, but the 2024 results are almost the same without it.

**2024 → 2025:** Same modelling approach, trained on an additional season of data. The model's top pick (Nick Daicos) finished 2nd; it underrated Matt Rowell's actual winning tally, predicting him 6th.

**2025 → 2026:** Same approach, trained on 2015–2025. 2026 also adds a board (`AFL.Brownlow.Predicted.Votes.2026.html`): a standalone page with the predicted and actual leaderboard, team totals, match-by-match votes and past results.

2026 was the model's best season, but the voting changed too: for the first time, [umpires were given player statistics before voting](https://www.afl.com.au/news/1469148/umpires-to-be-given-statistics-in-16-categories-before-casting-brownlow-medal-votes). The player with the most rating points got the 3 votes in 41% of games, up from 24–33% in 2018–2025.

## Is it better than the coaches' votes?

Yes. The simplest rival gives 3-2-1 to the three players with the most coaches' votes. Over 1,762 games from 2018 to 2026, each season predicted from earlier ones only, the model found the 3-vote player in 62.0% and the coaches' votes in 54.9%. The model was ahead in all nine seasons.

[`analysis/baseline_and_win_chances.R`](analysis/baseline_and_win_chances.R) runs that comparison. It also simulates each season 20,000 times to turn the predictions into medal chances: Daicos had a 78% chance in 2026, Cripps 30% in 2024 and Rowell 8% in 2025.

## Approach

The model uses cumulative link modelling (`clm` from the `ordinal` package) to handle the ordered, discrete nature of Brownlow votes (0/1/2/3). Key design decisions:

- **Training/test split by season** — trained on 2015 to the prior season, tested on the current season only
- **Feature standardisation** — numeric features scaled using training-set parameters only (center/scale stored and applied to test data to prevent leakage)
- **Feature engineering** — derived variables (e.g. `Ineffective.Kicks`, `Contested.Possessions.No.Mark`) to reduce multicollinearity between raw stats
- **Historical features** — prior season Brownlow and Coaches Association votes included to capture consistent performers

## Repository Structure

```
AFLBrownlowPredictor/
├── 2023/
│   ├── AFL.Brownlow.Prediction.Model.2023.Rmd   # Analysis and model code
│   ├── AFL.Brownlow.Prediction.Model.2023.html  # Knitted output
│   └── brownlow_data.csv                        # Input data
├── 2024/
│   ├── AFL.Brownlow.Prediction.Model.2024.Rmd   # Analysis and model code
│   ├── AFL.Brownlow.Prediction.Model.2024.html  # Knitted output
│   └── brownlow_data_2024.csv                   # Input data
├── 2025/
│   ├── AFL.Brownlow.Prediction.Model.2025.Rmd   # Analysis and model code
│   ├── AFL.Brownlow.Prediction.Model.2025.html  # Knitted output
│   └── brownlow_data_2025.csv                   # Input data
├── 2026/
│   ├── AFL.Brownlow.Prediction.Model.2026.Rmd   # Analysis and model code
│   ├── AFL.Brownlow.Prediction.Model.2026.html  # Knitted output
│   ├── AFL.Brownlow.Predicted.Votes.2026.html   # Board: predicted and actual votes, by player, team and match
│   └── brownlow_data_2026.csv                   # Input data
├── analysis/                                    # Model vs coaches' votes, and medal win chances
├── setup_renv.R                                 # One-time environment setup
├── .Rprofile                                    # Activates renv on project open
└── README.md
```

## Reproducibility

Input data is built by [AFLPlayerStats](https://github.com/CooperDenny/AFLPlayerStats) (`brownlow_data.R`).

Required packages: `tidyverse`, `ordinal`, `knitr`, `unglue`, `fastDummies`, `writexl`, `DT`, `caret`, `ggplot2`.

Package versions are not pinned yet: `renv.lock` has not been generated, and the `renv` activation line in `.Rprofile` is commented out. To pin them, run once and commit the result:

```r
Rscript setup_renv.R   # installs the packages above and writes renv.lock
```

then commit `renv.lock` and `renv/activate.R`.
