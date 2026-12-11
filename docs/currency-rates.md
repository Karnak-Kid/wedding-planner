# Currency rates

Everafter includes a dated snapshot so estimates work offline. The snapshot contains units of each currency per US dollar. Convert an amount from currency A to currency B by multiplying it by the rate for B and dividing by the rate for A. These are indicative planning figures. Card fees, bank spreads and a vendor's agreed rate can change the amount paid.

The bundled rates come from the [December 10, 2026 USD table](https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@2026-12-10/v1/currencies/usd.min.json) published by [Currency API](https://github.com/fawazahmed0/exchange-api) under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Only the planner's listed currencies are included.

## Refreshing the snapshot

1. Download the date-pinned USD table for the desired date using the URL pattern above. Check its `date` field against the requested date.
2. For each code in `currencyNames` in `lib/currencies.dart`, copy the corresponding number from the table's `usd` object into `currencyUsdRates`. Keep the precision supplied by the provider.
3. Verify that both maps contain the same codes, every rate is positive and finite, and USD equals 1. Update `currencyRateDate` and `currencyRateSourceUrl` together with this document.
