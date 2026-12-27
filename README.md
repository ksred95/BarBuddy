<p align="center">
  <img src="Pictures/icon.png" width="150" alt="BarBuddy icon">
</p>

<h1 align="center">BarBuddy</h1>

<p align="center">One small bar for almost everything you do on your Mac.<br>Press <b>Option + Space</b>, and type it the way you'd say it.</p>

<p align="center">
  <a href="../../releases/latest/download/BarBuddy.dmg"><b>⬇️ Download BarBuddy</b></a><br>
  <sub>Free · macOS 27 or later · Apple silicon</sub>
</p>

<p align="center">
  <a href="https://youtu.be/M50gM9T97nI"><img src="Pictures/video.png" width="640" alt="Watch the BarBuddy video"></a><br>
  <sub>Watch the 2½ minute tour</sub>
</p>

> **Made with AI, checked by a human.** BarBuddy's code was written by AI (Claude). A person came up with it, directed the design, and worked on and thoroughly tested it throughout. It's a free personal project, so if you find a bug, please [open an issue](../../issues).

## What it does

### 📅 Events and reminders
Type "Dinner with Mum Friday 7pm at Nino's" and press Return. It goes straight into Apple Calendar or Reminders. Repeats, shorthand and typos are fine.

<img src="Pictures/events.gif" width="720" alt="Typing an event into BarBuddy">

### ⏱️ Timers and alarms
"Pasta timer 8 minutes" starts one, and "alarm for 3pm" counts down to a time. There's also a stopwatch with laps and a Pomodoro. They all float above your other windows.

<img src="Pictures/timers.gif" width="560" alt="A timer, Pomodoro and stopwatch">

### 🌫️ Fewer distractions
Blur everything behind the bar with one click.

<img src="Pictures/blur.gif" width="640" alt="The blur clearing a busy screen">

### 📋 Clipboard history
Find text, links, pictures and files you've copied. Anything a password manager marks as private is never saved.

<img src="Pictures/clipboard.gif" width="560" alt="Searching clipboard history">

### 💷 Sums and currency
Answers appear as you type: `20% of 85`, `20 gbp to usd`, `50 uk to japan`. The last exchange rates are saved, so it works offline.

<img src="Pictures/currency.gif" width="720" alt="Converting currencies">

### 🚀 Open apps
Type a few letters and press Return. If you like, BarBuddy can take over Spotlight's Command + Space.

<img src="Pictures/apps.gif" width="640" alt="Finding an app">

### 📝 Notes
A simple notepad with folders, kept in your iCloud Drive. Press Control + Space to open it.

<img src="Pictures/notes.png" width="640" alt="The notes window">

### 🌦️ Weather
Type a place, or "will it rain in Leeds tomorrow", for the forecast. Save your favourites.

### ⚽ Football
Type a team for its score, next match and form, or "Premier League table" for the whole table. It covers the Premier League, the Champions, Europa and Conference Leagues, Germany's top three leagues and cup, and the Eredivisie. Prefer Soccer? Change the name in Settings.

### 📰 News
"News", "tech news" or "news about Ukraine" shows headlines from the Guardian and NPR.

### ✨ Quick answers and writing help
- **Answers:** "time in Thailand", "5 miles in km" or "how old is Gordon Ramsay?"
- **Writing:** highlight some text and type "make this shorter", "fix the spelling" or "translate this to French"
- **Reading:** "summarise this email" or "how many words is this?"

Writing help uses the AI built into your Mac, so it needs Apple Intelligence turned on. AI can be wrong, so check anything important.

## Install

1. [Download BarBuddy](../../releases/latest/download/BarBuddy.dmg), open it, and drag BarBuddy to Applications.
2. Open BarBuddy from Applications. **macOS will block it the first time.** Click **Done**.
3. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

**Why is it blocked?** Apple charges developers a yearly fee to have their apps checked, and this free app hasn't been through that. The full code is here if you'd like to look first.

BarBuddy opens its settings the first time, then waits quietly in the background. To get back to them, click the cog in the bar or open BarBuddy again.

## Permissions

macOS asks before BarBuddy can use any of these. Say no to one, and only that feature stops working.

| Permission | Why it's needed |
|---|---|
| **Calendar** | To add the events you type, and undo them |
| **Reminders** | To add the reminders you type, and undo them |
| **Paste from other apps** | For clipboard history |
| **Contacts** (optional) | To suggest addresses when you type a place |
| **Location** (optional) | To list nearby places first |
| **iCloud Drive** (optional) | To store your notes. You can keep them on your Mac instead |
| **Accessibility** (optional) | To read and replace highlighted text, and read the window behind the bar, when you ask. Off until you turn it on |

## Privacy

There's no account, no tracking and no BarBuddy server. Your notes, clipboard history and anything the AI reads are never sent to BarBuddy or anyone else, though notes sync through your own iCloud unless you keep them on your Mac.

These features go online, and you can turn each one off in Settings:

| Feature | What goes online |
|---|---|
| **Currency** | Exchange rates are fetched. Your amounts aren't sent |
| **Places in events** | What you type as a place goes to Apple Maps |
| **Weather** | The place you type goes to Open-Meteo, or Apple Maps if it can't be found |
| **Football** | Whole competitions are fetched from OpenLigaDB, never what you typed |
| **News** | The latest headlines are fetched, and searched on your Mac |
| **Facts** | The words of your question go to Wikipedia and Wikidata |

## Make it yours

<img src="Pictures/settings.png" width="560" alt="BarBuddy settings">

- **Features:** turn each one on or off
- **Shortcuts:** change the keys for the bar and notes
- **Look:** choose the bar's font, how it moves when it opens, and how strong the blur is
- **Defaults:** calendar, reminder list, event length, currencies, timer sizes and sounds

**To remove it,** use Uninstall in Settings. It clears BarBuddy's settings and saved data, and leaves your notes, events and reminders alone.

<details>
<summary><b>Build it yourself</b></summary>

You need macOS 27 and Apple's command line tools.

```bash
zsh build.sh     # builds and installs to Applications
swift test       # runs the tests
zsh make-dmg.sh  # makes the disk image
```
</details>

<sub>Exchange rates from the European Central Bank and <a href="https://www.exchangerate-api.com">ExchangeRate-API</a>. Weather data by <a href="https://open-meteo.com/">Open-Meteo.com</a>. Football data by <a href="https://www.openligadb.de/lizenz">OpenLigaDB</a>, ODbL 1.0. BarBuddy isn't affiliated with Apple.</sub>
