# Tallywise

Offline personal expense tracker for Android, built with Flutter.

<table>
  <tr>
    <td align="center"><img src="screenshots/home.png" width="200" alt="Home screen with total balance, monthly summary and budgets"></td>
    <td align="center"><img src="screenshots/charts.png" width="200" alt="Charts screen showing spending by category"></td>
    <td align="center"><img src="screenshots/debt.png" width="200" alt="Debt screen with the amount left and repayment history"></td>
    <td align="center"><img src="screenshots/transactions-dark.png" width="200" alt="Transactions list in dark mode"></td>
  </tr>
  <tr>
    <td align="center">Home</td>
    <td align="center">Charts</td>
    <td align="center">Debts</td>
    <td align="center">Dark mode</td>
  </tr>
</table>

*The name and amounts in these pictures are made up.*

## Features

- **Everything stays on the phone**: works offline, with no account
- **Expenses, income and transfers** between cash, bank, card and wallet accounts
- **Budgets** for the whole month or for one category
- **Charts** by week, month, year or any dates you choose
- **Debts**: money you owe or are owed, with part repayments, interest and due dates
- **Repeating entries** that add themselves on schedule
- **Search and filters** by type, account and category
- **Fingerprint lock** and optional daily reminders
- **Backup and restore**, and export to a CSV file for Excel or Sheets
- **Light and dark mode**, following your phone

## For developers

- `lib/core` – money, dates, theme (all colours live in `theme.dart`)
- `lib/data` – SQLite database and every balance calculation
- `lib/features` – screens

After changing tables in `lib/data/database.dart`, raise `schemaVersion`, add a
migration, and run `dart run build_runner build`.

    flutter test
    .\build_apk.ps1             # build the app
    .\build_apk.ps1 -Install    # build and install on the phone

**Back up `android/release.jks` and `android/key.properties` privately.** Updates
must be signed with this key; without it the app has to be uninstalled first,
which erases its data.
