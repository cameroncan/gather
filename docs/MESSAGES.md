# Gather: Announcement Formats

## Principles

1. **One message per community per day at most**, posted to that community's Announcements group.
2. **Sectioned by group, in the same order every time**, so a parent can scroll straight to
   their child's group.
3. **Each group section stands alone.** An event shared by *some* groups is repeated in each of
   their sections. An event for the *whole* community goes once in an "All Youth" / "All Primary"
   section at the top.
4. **Digest:** every group appears, with "nothing this week" where that applies, so silence is
   never ambiguous. **Reminders:** only the groups with something the next day.
5. **Names, place names and addresses only.** Home addresses are allowed here, since this is
   WhatsApp, but never on public pages or calendar feeds. No phone numbers.
6. **Section order** — Youth: Young Women, Deacons, Teachers, Priests. Primary: Younger Girls,
   Older Girls, Younger Boys, Older Boys.
7. **Text is built at the moment Send is tapped**, so it is always current.
8. **Places in the church building show no street address**; everyone knows where the church is.
   Other shared places and typed-in homes show theirs. The church itself isn't mentioned at all
   (no "📍 Church"): it's where things are unless the message says otherwise.
9. **Changes since the last message** are marked at the start of the line, in place of the usual
   icon: 🔄 … _time changed_ / _place changed_, ❌ … ~struck through~ _cancelled_, 🆕 for something
   new. A place that changed is always shown, even when it's the church. The send page also lists gaps (no title, place or person in charge) for
   leaders to fill in; gaps never appear in the message itself (it says _details coming_).

10. **The same icon always means the same thing**, in both communities, so parents can scan:

    | Icon | Means |
    |---|---|
    | 🎯 | Activity (Youth and Primary) |
    | 📖 | Sunday lesson |
    | ⭐ | Special event |
    | 📍 · 👤 / 👥 · 📝 | Where (left out when it's the church) · who's in charge or teaching (one / several) · notes |
    | 📋 | A Sunday assignment (the role name says which) |
    | ❌ · 🚫 | Cancelled · no-meeting day |
    | 🔄 · 🆕 | Changed · new since the last message |
    | 📅 · ⏰ · 🔔 | Weekly announcement · reminder · update |

The builder is `app/src/lib/announce/render.ts`; `npm run test:unit` checks the formats below.

WhatsApp formatting: `*bold*`, `_italic_`, `~strike~`. Line breaks and emoji work through
`wa.me/?text=` (URL-encoded).

## Weekly digest (Sun 3:00 pm)

```
📅 *YOUTH · Week of Nov 30*
Find your group below 👇

*━━ ALL YOUTH ━━*
⭐ *Sat Dec 5, 10:00–12:00* – Christmas service project
    📍 Church parking lot

*━━ YOUNG WOMEN ━━*
🎯 *Wed 7:00–8:30* – Christmas ornament crafts
    📍 Smith home, 12 Oak St · 👥 Ava M., Mia R.
📖 *Sun* – "Lesson title"
    👥 Emma L., Sister Brown
📋 Greeting: Ava M., Mia R.

*━━ DEACONS ━━*
🎯 *Wed 7:00–8:30* – Food bank service _(with Teachers)_
    📍 Food Bank · 👥 Ethan B., Liam K.
📖 *Sun* – "Lesson title"
    👥 Owen P., Bro. Smith
📋 Passing: Ethan B., Liam K., Owen P., Ben H.

*━━ TEACHERS ━━*
🎯 *Wed 7:00–8:30* – Food bank service _(with Deacons)_
    📍 Food Bank · 👥 Ethan B., Liam K.
📖 *Sun* – _lesson details coming_
📋 Bread: Jacob T.

*━━ PRIESTS ━━*
🎯 *Wed 6:30* – Temple baptisms (leave from church)
    📍 Temple · 👤 Noah S.
📖 *Sun* – "Lesson title"
    👥 Caleb W., Bro. Jones
📋 Blessing: Noah S., Caleb W.

📆 Full schedules & calendar: gather.example/y/k3x9
```

Primary (1st/3rd-Wednesday week; no Sunday section):
```
📅 *PRIMARY · Week of Nov 30*
Find your group below 👇

*━━ YOUNGER GIRLS ━━*
🎯 *Wed 7:00–8:30* – Christmas cards for the care home
    👤 Sister Lee

*━━ OLDER GIRLS ━━*
…
*━━ YOUNGER BOYS ━━*
…
*━━ OLDER BOYS ━━*
…

📆 Full schedules & calendar: gather.example/p/m2q7
```
In weeks without a Primary activity, every section shows _"No activity this week"_. The Primary
digest still goes out those weeks, so parents never wonder whether they missed it (decided 2026-11-25).

## Day-before reminder (8:00 am)

Tuesday, for Wednesday:
```
⏰ *YOUTH · Tomorrow (Wed Dec 2)*

*━━ DEACONS & TEACHERS ━━*
🎯 7:00–8:30 – Food bank service
    📍 Food Bank · 👥 Ethan B., Liam K.

*━━ PRIESTS ━━*
🔄 6:30 – Temple baptisms _time changed_
    📍 Temple · 👤 Noah S.

*━━ YOUNG WOMEN ━━*
❌ 7:00–8:30 – ~Christmas ornament crafts~ _cancelled_
```

In a reminder, a section header may join groups whose content is identical ("DEACONS &
TEACHERS"). That keeps the message short while each parent still finds their group's name.

Saturday, for Sunday:
```
⏰ *YOUTH · Tomorrow (Sun Dec 6 · Fast Sunday)*

*━━ DEACONS ━━*
📖 "Lesson title"
    👥 Owen P., Bro. Smith
    https://www.churchofjesuschrist.org/…
📋 Passing: Ethan B., Liam K., Owen P., Ben H.

*━━ TEACHERS ━━*
…
```

## Length budget

With 4 youth groups, a full youth digest is roughly **1,100–1,600 characters**. URL-encoding
roughly **doubles** that inside the `wa.me` link: spaces, line breaks and symbols like "–", "·"
and "━" each become 3–9 characters, and an emoji becomes 12.

**Measured (Phase 0, Android):** a 16,031-character `wa.me` link (a 7,813-character message)
arrived intact. See `spikes/wa-link/README.md`.

### Budget and safeguards

| Safeguard | Rule |
|---|---|
| **Link budget** | **8,000 characters** of encoded `wa.me` URL per message. That's half the longest link verified, about 3.5× a normal week. Revisit after iPhone testing. |
| **Field limits** (counter shown in the editor) | Title 60 · place name 60 · address 80 · notes 200 characters |
| **Long notes** | Anything over the limit appears in WhatsApp as "…more details: <group page link>"; the full text lives on the group's page |
| **Over budget** | The send page **splits at group boundaries** into "Part 1 of 2", "Part 2 of 2", each with its own Send button. Group sections never split internally. |
| **Fallback** | **Copy text** is always offered beside Send. It has no length limit. |

The link length is computed before the Send button renders, so a message can never go out
silently truncated. The worst case is an extra tap.

## Update (a leader asks)

```
🔔 *YOUTH · Update*
Wednesday moved to the gym

*━━ DEACONS & TEACHERS ━━*
🔄 *Wed Dec 2 7:00–8:30* – Food bank service _place changed_
    📍 Gym · 👥 Ethan B., Liam K.
```

An update covers today through the date the leader picks (up to a week) and shows only what changed
since the last message sent for those dates (everything, if nothing was sent).
