# dampchat

A Matrix chat client built with Flutter for Android, iOS, Windows, Linux and
web. It uses Famedly's [Matrix Dart SDK](https://pub.dev/packages/matrix)
with vodozemac for end-to-end encryption, and has a Discord-style layout:
spaces, a room list, the chat, and a member list.

dampchat talks to any standard Matrix homeserver and works alongside
Element, FluffyChat and other clients on the same account and in the same
rooms.

## Features

### Account and encryption

- **Sign in** with a password (username, full Matrix ID or email) or through
  the homeserver's own login page in the browser (Matrix OAuth / "next-gen
  auth"), which is how email login works on matrix.org. The session is
  restored on the next launch.
- **Create an account** from the sign-in screen ("New to Matrix? Create an
  account"): checks the username is free, then walks through the server's
  sign-up steps (terms, registration token, CAPTCHA or email in the
  browser). Servers that use Matrix OAuth open their own sign-up page.
- **End-to-end encryption** for every new direct chat and room; an
  unencrypted room can be switched to encrypted from its settings.
- **Session verification** with emoji comparison or by **QR code** (every
  platform shows its code; Android and iOS can scan the other session's),
  and **key backup** recovery with the recovery key or passphrase, so a new
  device can read older messages. A banner nudges you until the session is
  verified. Your other sessions are listed with their verification state,
  last activity and IP; you can **rename** them, **sign them out** one at a
  time or **sign out of all other sessions** (confirmed with your password,
  or on the account page for OAuth servers).
- **Offline device** (dehydrated device, MSC3814): with key backup set up,
  the app keeps an encrypted stand-in device on the server so messages sent
  while all your sessions are offline can still be decrypted later. On by
  default in Settings › Encryption; needs server support.
- **Presence**: a green (online) or amber (away) dot on DM avatars, members
  and the profile sheet, "Last seen" times, and a status message you set on
  your profile. Other people's status shows on their profile sheet and under
  their name in the member list. Turn off "Share when I'm online" in
  Settings › Privacy to stop sharing it. Needs the server to have presence
  enabled; if it doesn't, setting a status says so.
- **Ignored users** list in Settings › Privacy with an Unignore button.
- **Your profile**: tap your own avatar or name at the bottom of the room
  list (or the avatar in the collapsed sidebar, or Settings › Profile) to see
  your Matrix ID, homeserver and device, and change your display name and
  profile picture (shrunk to 512px). On Matrix 1.16+ servers you can also
  share your time zone (`m.tz`) and add, edit or remove custom profile
  fields. Anything the homeserver manages itself (`m.profile_fields`
  capability) is shown read-only.
- **Manage account and devices** link in Settings that opens the
  homeserver's account page.
- **Settings search**: type a word at the top of Settings to find a
  setting by its name, description or a related word ("dark" finds light
  or dark mode, "font" finds text size, "ding" finds the notification
  sound); small typos still match. Picking a result opens its section,
  scrolls to the setting and flashes it. On desktop the search box is
  focused when Settings opens, and **Ctrl+F** jumps back to it.

### Spaces, rooms and chats

- **Space picker** to switch between Home and your spaces, create or join a
  space, and open a space's settings.
- **Room list** sorted by latest activity, with invites and favourites on
  top, unread counts, a "New" line at the first unread message, and an
  optional list of a space's **threads** alongside its rooms (on by
  default, Settings > Appearance > Room list). Each row
  previews the latest message, or the latest reaction ("Sam reacted 👍 to
  "see you there"", custom emoji shown as their image).
- **All chats in one list** (Settings > Appearance > Room list): every room
  and direct message from every space in one list, with filter pills under
  the header for All, Unread (with a count), Favourites, DMs, or a single
  space (also pickable from the header's switcher). The filter is
  remembered on the device. Rooms in a space show the space's picture
  peeking out behind the room's picture (hover it for the space's name),
  which can be turned off in the same place.
- **Avatars show instantly** after the app starts: small room and people
  avatar thumbnails are saved on the device (capped at 16 MB, least
  recently shown dropped first, deleted on sign-out; not on web, where the
  browser caches them).
- **Resizable, collapsible sidebar** on desktop and tablets: drag the edge
  between the room list and the chat to resize it (double-click resets),
  or collapse it to a rail of room avatars with unread badges and name
  tooltips (button by Settings, Ctrl+Shift+D, or drag it closed); the
  rail's space menu also holds search, the inbox and space settings. Width and
  collapsed state are remembered per device.
- **Picks up where you left off**: the app reopens the space and room you
  had open when you closed it, on phones too (a phone that was on the room
  list opens to the list). Wide windows also reopen the space's last room.
  Switching spaces lands on the last room you used there. Settings >
  Startup can instead always open Home or a space you pick.
- **Room actions** (long-press or right-click): favourite, mark as read or
  unread, notification level, invite people, room settings, accept or
  decline invites (or decline and ignore the sender), leave.
- **Pending invites**: when you have invites, the top of the space picker
  lists every space, room and direct chat invite with who sent it, their
  message, the topic and member count, and Join / Decline buttons (with
  "Decline and ignore sender" for spam). Joining a space switches to it.
  Opening an invited room shows the same details on a full invite card.
- **Invite people** to a room or space from the room's ⋮ menu, the member
  list's add-person button, the room list's actions, the space picker, or
  room and space settings: search the user directory or people you already
  chat with, or type a full Matrix ID, pick several, and add an optional
  message. Shown only where your role lets you invite.
- **New chat**: start a DM by user ID, join a room by `#alias` or `!id`, or
  create a new encrypted room.
- **Explore public rooms** (space picker menu or New chat): search the room
  directory of your server or any other, page through results, and preview
  a room (name, topic, members, join rule) before joining.
- **Ask to join** (knocking) rooms set to "Ask to join", with an optional
  message. Pending requests are listed in Explore and can be cancelled.
  Moderators see an "Asking to join" group in the member list with Let in
  and Deny.
- **Room upgrades**: the Upgrade button next to Room version in room
  settings moves the room to a newer version, optionally inviting everyone
  and swapping it into its spaces. A replaced room shows a banner that
  takes you to the new one (or offers to ask to join if it's closed), and
  the new room links back to the old messages.
- **Archived rooms** (space picker menu): rooms you left or were removed
  from, with their history read-only, and Rejoin or Forget.
- **Report** a message, user, room or space to your homeserver's admins,
  with a reason and the option to also ignore the user or leave the room.
- **Room and space settings**: name, topic, picture (tap it to upload a new one, shrunk to 512px, or remove it), addresses, room
  directory visibility, guest access, history visibility, encryption, the
  rooms in a space, image packs, and roles and permissions, including a
  **Give someone a role** screen with member search. Tap a room's name in
  its header to open them.
- **Member colors**: space admins (anyone allowed to send the space's
  `com.dampchat.member_colors` state event) give members a color in Space
  settings. Every member sees those names in that color in the space and
  every room in it, and in Cards style their message cards can be tinted
  too (a per-device switch).
- **User profile sheet** from any avatar or name, the member list, or the
  members listed under Roles & permissions in room and space settings: send
  a message, mention, copy user ID, verify, ignore, and for moderators change
  role, remove from the room or space, ban or unban, and remove their recent
  messages. Only actions your power level allows are shown. It also shows how many
  **rooms in common** you have, in a collapsed section you can tap to open.
- **Remove (kick) people** from a room or space, from their profile sheet or
  by right-clicking / long-pressing them in the member list. Confirm with an
  optional reason. Removing someone from a space also offers to remove them
  from the rooms inside it (all ticked by default) in the same step.
- **Former members with a role**: banned people and people who left keep
  their entry in the room's power levels until it's removed. Roles &
  permissions lists them separately with a **Clear role** button, and
  setting anyone back to the default role removes their entry.

### Messages

- **Rich text**: Markdown in the composer with a formatting toolbar and
  links, sent as Matrix HTML and rendered in the timeline. On phones and
  narrow windows the emoji, GIF and formatting buttons sit in a row above
  the text that shows only while you're typing, so the text gets the full
  width.
- **@mentions**: typing `@` in the composer lists the room's members
  (and @everyone, if you're allowed to notify the whole room), narrowing
  as you type by name or user ID. Tap one, or use Up/Down and Enter or Tab
  on a keyboard, to insert a mention that pings that person (a pill plus
  `m.mentions`; @everyone sends an `@room` mention). Typing a member's
  name or user ID part in full (`@mitch`, any capitalisation) mentions
  them too, even without picking from the list. Tap a mention pill in a
  message to open that person's profile card.
- **Media**: send photos, videos and files from the attach button, by
  dragging files onto a room or thread (Windows, Linux, web, Android, and
  iPad or iPhone from Files, Photos or another app), or by pasting them (an
  image or screenshot, or files copied in Explorer, a Linux file manager,
  the iOS Files app or an Android file manager or keyboard clipboard, or
  tapped in the keyboard's paste suggestion on iPhone or clipboard bar on
  Android; any file or screenshot on web). Like Discord, attached files wait above the
  composer as thumbnails (image, video first frame, or file name and size)
  with an X to remove each, **Remove all** when there are several (with
  Undo) and a + to add more; the composer works as
  usual (formatting, mentions, emoji), and Send sends the files with your
  text as the first file's caption. In Cards style a caption shows in a
  card above its media.
- **Share from other apps** (Android and iOS): dampchat is in the system
  share sheet for photos, videos, files, links and text, up to 20 at once.
  A "Share to…" picker asks which chat to send it to: search chats and
  people, filter by People, Rooms or a space, with the chats you share to
  most and lately listed first. You can remove files and add a message
  there; the chat then opens with the files waiting above the composer and
  the text in it, ready to send. HEIC photos from iOS arrive as JPEG. On
  iOS the release build needs the Share Extension's provisioning profile
  ([docs/releases.md](docs/releases.md#4d-share-sheet-share-extension-app-id-and-profile)).
  Attachments show an upload progress bar while they're sent, with
  **Cancel** to stop the upload and take the message out. Images, GIFs and videos show inline (HEIC photos from iPhones too, also on
  Windows and Linux, which decode them with a bundled libheif), with a zoomable image
  viewer (click or tap the black around the image to close it) and a video
  player. From either, swipe right for the photo or video sent before it in
  the chat and left for the one sent after, as if they lay in a row in the
  order they were sent (arrow buttons and keys on desktop); on phones and
  tablets, drag up or down to close it. GIF links show as GIFs, with tap to play or
  pause.
- **Sending and failed messages**: a message shows faded with a clock
  while it's sent (attachments show their upload bar). One that fails says
  why under it (too big for the server, no connection, sending too fast,
  not allowed to post, ...) with **Retry** and **Delete**; long-press,
  right-click or tap its red icon for the same plus Copy text and, for a
  file with a caption, Send just the text. Failed attachments are kept on
  the device (not on web) so Retry works after a restart. Messages cut off
  by a dropped connection, an expired session or the app closing are sent
  again on their own once the server can be reached (or the app starts
  again). Files over the
  server's upload limit are flagged above the composer and Send waits until
  they're removed.
- **Room media**: "View media" in a room's ⋮ menu lists every photo,
  video, audio clip and file sent there, newest first and grouped by month,
  in Photos & videos / Audio / Files tabs. Encrypted rooms are decrypted on
  the device. Tap to open or download; long-press for Show in chat. In
  the photo / video viewer, swipe left or right (or use the arrow buttons
  and keys on desktop) to move between items, in the grid's order
  (newest first).
- **Audio player**: audio files and voice messages, encrypted or not, play
  inline with play / pause, seeking, elapsed and total time, 1× / 1.5× / 2×
  speed and download. Voice messages from Element and FluffyChat show their
  waveform (MSC3245/MSC3246), and only one clip plays at a time.
- **Copy image** from the message menu (right-click or long press) or the
  image viewer's copy button puts the picture on the system clipboard. GIFs
  stay animated where the platform allows (Windows, Android, iOS); web and
  Linux copy a still image.
- **Message info and source**: the message menu (right-click or long press)
  shows who sent the message (name and Matrix ID) and the exact date and
  time it was sent (and edited). **View source** shows the event JSON, with
  the decrypted and the original encrypted event in separate tabs for
  encrypted messages, each with a Copy button.
- **Mark as unread** from the message menu (right-click or long press)
  makes that message the first unread one: the room shows as unread (also
  in Element and other clients that support `m.marked_unread`) and the red
  "New" line sits above that message when you come back. It stays unread
  while you remain in the room, until you send a message, press Escape or
  open it again.
- **GIF search** in the composer through KLIPY (built in) or GIPHY with
  your own API key, chosen in Settings > Media. On wide windows the GIF and
  emoji buttons open one popover just above the composer, right-aligned to
  it, with GIFs and Emoji tabs; phones keep the bottom sheets. Results show
  in columns at each GIF's own shape. On Windows the picker shows still
  previews and plays only the GIF under the mouse, because many GIFs
  animating at once crashed the NVIDIA graphics driver; Settings > Media >
  Play all GIFs in the picker turns that off at the user's own risk. The GIPHY key is kept in
  the platform's secure storage on that device only.
- **Pause animations in the background** (desktop, Settings > Media, on by
  default): while dampchat isn't the active window, GIFs, animated emoji
  and avatars, and the typing dots hold still, and anything else that keeps
  drawing for a few seconds (a spinner) is paused too, so an idle window
  draws nothing and leaves the GPU alone. New messages, the room list and
  unread badges still update while it's in the background. Added after the
  NVIDIA driver crashed dampchat while it sat unfocused in the background.
- **Pause GIFs while scrolling** (Settings > Media, on by default on
  desktop, off on phones and web): while a message list scrolls, GIFs,
  animated emoji and other looping animations hold their frame and carry on
  a moment after it stops. Another guard against the NVIDIA driver crash.
- **GIF playback slider** (Windows, Settings > Media, per device): five
  steps from "Only when I point at them" (GIFs, animated emoji in reactions,
  messages and the room list, stickers and avatars hold still and play on
  hover; click a GIF to keep it playing), through "Emoji play, GIFs on
  hover", "Emoji play, one GIF at a time" (only the newest GIF on screen,
  or the hovered or clicked one, plays) and "Play, pause while scrolling"
  (the default), to "Always play".
  It replaces the Pause GIFs while scrolling switch on Windows, for users
  whose NVIDIA driver still crashes with GIFs on screen.
- **Reactions** with an emoji picker and recent emoji, **replies**,
  **pinned messages**, and **threads** (create, reply and view). On
  desktop, hovering a message shows your 3 most recently used emoji
  (Unicode or custom) in its toolbar for one-click reactions; on phones,
  long-pressing a message shows 6 at the top of its menu. In Settings >
  Reactions > Quick reactions you can instead pick your own 6 (synced to
  your account): desktop shows the first 3, phones all 6. On wide windows
  the reaction emoji picker can be resized by dragging its edges or
  corners: the emoji grow with it (or, with Settings > Reactions >
  Resizing the picker set to Show more emoji, more fit per row at the same
  size), the size is remembered on that device, and double-clicking an
  edge resets it.
- **Message gestures** (Settings > Gestures): choose what double tap,
  triple tap, swipe right and swipe left do to a message: react with any
  emoji (Unicode or custom), reply, reply in a thread, edit your own
  message, open the message menu, save it for later, or nothing. By
  default double tap reacts with 👍 and swipe right replies. Swipes are for touch screens; with a
  mouse, dragging selects text. Saved in account data, so every device
  agrees.
- **Edge swipe back on iPhone**: in a room, swipe in from the left or right
  edge of the screen to slide back to the room list, like Android's back
  gesture. The room follows your finger with the room list underneath.
  Message swipes ignore the edge strip, so the two don't clash. Can be
  turned off in Settings > Gestures (per device).
- **Hiding the keyboard on iPhone and iPad**: with the on-screen keyboard
  open, tap anywhere outside the text box to put it away, or swipe down on
  the message box or from the messages onto it, as in Messages. Scrolling that stays
  within the messages leaves it open.
- **Polls**: create one from the attach menu (2 to 20 answers, single or
  multiple choice, results shown live or only when it ends), vote and
  change your vote, and end your own poll. Polls from Element and other
  clients show as polls too.
- **Shared lists** (List in the composer's + menu, a room's ⋮ menu > Lists, or
  the header button once the room has one): any number of checklists per room, such as groceries or
  packing. Anyone who can post in the room can make, rename and delete
  lists, and add, edit, check off and remove items; everyone sees changes
  live, without notifications. Paste several lines to add an item for each.
  Lists are stored in the room itself, end-to-end encrypted like its
  messages, with no extra server. Changes made offline are sent later, and
  someone who joins later gets the current lists as soon as a member who has
  them is online with dampchat open. Other Matrix apps don't show them
  ([docs/shared-lists.md](docs/shared-lists.md)).
- **Edit your sent messages** (in rooms and threads) from the hover toolbar,
  the long-press menu, or Up arrow in an empty composer on desktop. Edits
  follow the spec's `m.replace` and show "(edited)" to everyone.
- **Edit captions on files you sent** (images, videos, audio and files):
  add a caption where there was none, change it, or clear the composer to
  remove it. The edit carries the whole file, so Element and other clients
  show the new caption too.
- **Drafts**: an unsent message stays in a room's (or thread's) composer
  when you switch away, with its reply and attached files, and comes back
  when you return. The room list shows "Draft:" and the text for rooms with
  one. Draft text and replies are kept on this device across restarts
  (attached files only until the app closes) and are cleared on sign out.
  **Discard draft** in the composer's + menu throws away the text, files
  and reply at once (with Undo).
- **Custom emoji and stickers** from MSC2545 image packs: upload your own
  packs for a room or space, use them in messages and reactions, with
  `:shortcode:` autocomplete (tap a suggestion, or use Left/Right and
  Enter or Tab on a keyboard; Esc hides the row). A complete `:shortcode:` (custom or Unicode,
  like `:thumbsup:`) turns amber in the composer to show it will be sent as
  an emoji; Unicode ones are sent as the emoji character. Double-tap a message to react with your chosen
  reaction (see Message gestures). Emoji uploaded as GIFs play on repeat in messages, reaction chips
  and the picker (Settings > Media > Play animated emoji turns that off).
- **Custom emoji saved on the device** (Android, iOS, Windows, Linux):
  every custom emoji from your own pack and from the rooms and spaces you
  are in is downloaded ahead of time and kept on disk, so it shows straight
  away after a restart and offline. Failed downloads are retried, and an
  emoji that still can't load shows its `:shortcode:`, never its mxc://
  address. Settings > Reactions > Custom emoji downloads shows how much space they take
  (capped at 512 MB), with Clear and a "Download all custom emoji" switch.
- **Emoji suggestions without a colon**: pause on a word of 3+ letters
  that starts an emoji name ("pizz", "thumb", a custom emoji's name) and the
  same suggestion row shows; tap one or press Tab. Enter still sends and the
  arrow keys still move the cursor, and everyday words like "the" or "for"
  stay quiet. Turn it off in Settings > Reactions > Emoji suggestions.
- **Big emoji**: a message of only emoji (up to 10, Unicode or custom) shows
  them large, like a sticker, with no card around them.
- **Emoji picker size**: Settings > Reactions sets how many custom emoji and
  how many system emoji fit in a row of the picker (3 to 12 each), so
  detailed custom emoji can be bigger. Cells stay square.
- **Recently used emoji**: the picker's first tab mixes your recent custom
  and system emoji in the order you used them. Settings > Reactions >
  Recently used sizes picks how the two sizes meet there: custom at the
  system size, system at the custom size, or each at its own size in a
  staggered layout.
- **Custom emoji sorting**: each image pack in the picker shows the custom
  emoji you used most recently first (then A to Z), or switch to Most used
  (the ones you pick most often first) or Alphabetical from the sort menu
  over the pack or in Settings > Reactions. The choice is saved on this
  device; recent use and use counts sync through account data.
- **Custom emoji size**: Settings > Reactions has a slider for how big
  custom emoji show inside message text (16 to 128 px, or "Match text size"
  to follow Appearance > Text size), independent of the text around them,
  and a second slider for custom emoji in reaction chips under messages.
- **System emoji size**: the same pair of sliders for standard (Unicode)
  emoji in message text and in reaction chips, each with "Match text size",
  plus a "Same size as custom emoji" switch (off by default) that makes
  them follow the custom emoji sliders.
- **Same emoji everywhere**: Windows, Linux and Android draw emoji with a
  bundled copy of Google's Noto Color Emoji (Unicode 17, with flags), so
  newer emoji don't show as empty boxes or fall apart into pieces on systems
  with an older emoji font. It is Google's vector version converted to flat
  color layers that Windows 10 can draw, so emoji stay sharp at any size
  (see tool/emoji_font/README.md for updating it). The emoji picker offers
  everything up to Emoji 17. iOS and macOS use Apple's emoji; web uses the
  Noto Color Emoji that Flutter web already loads from Google Fonts.
- **Read receipts** ("seen by" avatars) and **typing indicators**, each of
  which you can turn off in Settings > Privacy.
- **Link previews** that play in the app: the services' own embedded
  players for Spotify (songs, albums, playlists, artists, podcasts and
  episodes; sign in to Spotify in Settings > Media for whole songs where
  the device's webview supports Spotify's protected audio), Apple Music,
  and YouTube Music songs (the YouTube player);
  our own music card where there's no webview (e.g. Linux) and for
  YouTube Music playlists; YouTube videos inline or in a full window, and X (Twitter),
  Reddit and Instagram posts and reels shown with the site's own embed in a
  webview (a website preview where that can't load; Instagram captions are
  optional; Reddit share links like `reddit.com/r/<sub>/s/<code>` are
  followed to the post they point at). Other
  website links get a card with the site, title, description and picture,
  fetched by your homeserver so the site never sees your IP. Each kind can
  be turned off in Settings > Media, and website previews separately for
  encrypted rooms. Settings > Media > Autoplay videos in link previews (off
  by default) starts videos in Reddit, X and Instagram posts and YouTube
  cards by themselves, muted (in the apps; on web only YouTube autoplays).
  When it's off, the apps also stop posts that would start their own video
  (Reddit's player), so videos wait for you to press play.
  In the apps, embedded pages can't read the device's motion and
  orientation sensors.
- **Message styles**: Flat or Cards, from Settings > Appearance, with a
  live preview there that also follows card width, card tint, corner
  roundness and avatar shape as you change them. Cards take 80% of the width
  by default (adjustable from 50% to 100%): other people's on the left,
  yours on the right with the name next to your avatar.
- **Room events** (Settings > Appearance > Show room events, off by
  default): joins, leaves, invites, kicks and bans, name/topic/picture
  changes, role changes, pins, encryption and other room changes show as
  small centered lines between messages. Three or more in a row fold into
  one line that opens with a tap.
  Tapping an event opens its details: who did it and exactly when, each
  field before and after, and actions (open the people involved, change it
  back where you're allowed, copy link or ID, view source, report, remove).
  Pin events show the pinned (or unpinned) message with a jump to it.
  Room picture and profile picture changes show the old and new picture.
- **Room list spacing**: a slider in Settings > Appearance from tighter to
  roomier rows (Compact and Comfortable are stops on it), previewed with
  your own rooms as you drag.
- **Remove** your own messages (or others', as a moderator), copy text, and
  jump to the latest message.
- **Select text** on phones: long-press a message and pick Select text to
  open it with the whole text selected, then drag the handles to copy just
  part of it (captions too). On desktop and web, select with the mouse.

### Themes and appearance

All in Settings > Appearance, saved on the device unless noted:

- **Light, dark or system** mode, each with its own palette.
- **Built-in themes** (Damp, Midnight, Forest, Dusk, Ember, Ocean, Graphite,
  High contrast; Damp light, Paper, Sky, Blossom, Mint, High contrast light),
  a **make a theme from one color** generator, and **every color editable**
  (accent, text on accent, chat, room list, menus, composer, message cards,
  hover, selected, dividers, text, secondary text, links, emoji shortcodes,
  success, danger) with a color picker that shows text contrast.
- **Text size** from 8 to 32 pt for the whole app, and a **font** (any font
  installed on the device). Zoom it from anywhere with Ctrl+mouse wheel,
  a trackpad or two-finger touch pinch, or Ctrl+plus / Ctrl+minus (Ctrl+0
  resets to 14 pt); ⌘ on a Mac. The image viewer keeps its own zoom.
- **Corner roundness** of cards, the composer, buttons, dialogs and menus,
  and **avatar shape** (circle, rounded or square).
- **Chat backgrounds**: a color or an image (with dim and blur) behind
  messages, as a default for all rooms and per room (Room settings >
  Background). The Matrix spec has no room background, so these live in
  your own account data (`com.dampchat.chat_background`, global and per
  room): only you see them and they follow you to your other devices.
  Images are uploaded to your homeserver unencrypted.
- **Copy theme / Paste theme** shares a theme as JSON between devices or
  people; **Reset theme** goes back to the defaults.
- **Motion**: on phones a room slides in over the room list and slides
  back out on Back; a picture grows out of the chat into the image viewer
  and shrinks back; new messages glide in at the bottom; the reply and edit
  bar slides open; side panel pages and unread badges fade in; a room's
  messages fade in once loaded, with a spinner only if loading takes a
  moment. All short (under a quarter second). **Reduce motion** turns them
  off, and they're also off when the device's own reduce motion /
  remove animations setting is on.

### Search

- **Message search** across all your chats, including encrypted ones
  (searched on the device), with `in:` and `from:` filters, and jumping to
  the matching message in its room.
- **Date range**: the Date range chip opens a calendar to pick a begin and
  end day (both included), or type `since:2026-12-01` / `until:2026-12-14`.
  With an end date in the past, encrypted rooms jump straight to that day
  (server `timestamp_to_event`) instead of reading newer history first.
- **Full-history search** (Android, iOS, Windows, Linux): dampchat saves a
  copy of every room's message history on the device, decrypted, and
  searches that, so every message in every room is found at once, not just
  what the server can see. It reads recent history in all rooms first, then
  keeps going back to the start of each room, adds new messages, edits and
  deletions as they arrive, and catches up after a restart. Messages whose
  keys the device doesn't have (and the key backup doesn't either) stay
  unsearchable and are retried when keys arrive. Until a room is fully
  saved, the server's search (unencrypted rooms) and the page-at-a-time
  search (encrypted rooms) fill in.
- **Settings › Search** turns full-history saving on or off (off deletes
  the copy), pauses downloading older messages, shows how many rooms are
  done, and shows the **storage used** by the saved history and by the
  app's message cache, with a button to delete the saved history and start
  over. The web version searches without a saved copy.
- On wide windows (900 px and up by default) search opens as a **panel right of the
  chat**, in place of the member list. Results stay while you open them one
  after another; the last one opened is highlighted. Escape or the » button
  closes it. Phones and narrower windows open search full screen.
- The **right side panel** on wide windows also holds the member list,
  room media, pinned messages, a room's lists, threads and single threads, and
  room or space settings, one at a time. Media, pins, lists, threads and room
  settings follow you when you switch rooms. Pages opened from settings
  (background, emoji packs, roles, member colors) open inside the panel with
  a back arrow. A thread
  opened from the threads list, search or the inbox stacks on top, and its
  back arrow returns to where you were. The » button (or Escape) collapses
  the panel; narrower windows open these full screen. On desktop and web,
  **Settings › Appearance › Layout** sets how wide the window must be for
  panels (and a docked call) to sit beside the chat, showing the current
  window's width live. When a panel would leave the chat too narrow, the
  room list shrinks to its picture rail until the panel closes.

### Inbox

- **Inbox** of the times someone @mentioned you, replied to one of your
  messages, or posted in a thread you started, newest first, across every
  room. Encrypted rooms are covered: messages are checked on the device
  after decryption (what it has stored, the server's notification list,
  and new messages as they arrive), and "Look further back" reads older
  history.
- Unread items are tinted, bold and dotted, and the inbox button (room
  list header, and the collapsed rail) shows the unread count. Items turn
  read when you read that room or thread, when you open them, or by hand
  (the dot toggles read/unread; Mark all as read). Filter by Mentions,
  Replies or Unread only.
- Tapping an item opens its room at that message, or its thread. On wide
  windows the inbox opens as a panel beside the chat and stays open.

### Saved for later

- **Save for later** a message you can't get to right now: from its menu
  (long press / right-click), the bookmark on the hover toolbar, a gesture
  (Settings > Gestures) or **Alt+S** over a message. Saved messages show a
  small bookmark.
- They wait in the inbox's **Saved** tab, newest saved first, until you
  tick **Done** (with Undo). It's a to-do list, not favourites: opening one
  jumps to it (or its thread) but keeps it in the list.
- The inbox button shows a bookmark badge with how many are left.
  **Ctrl+Shift+L** opens the Saved tab.
- The list syncs to your other devices through account data
  (`com.dampchat.saved_messages`), which holds only room and event ids,
  never message text.

### Keyboard shortcuts (desktop and web)

- **Ctrl+K** (⌘K on Mac) opens a quick switcher to jump to any room,
  person or space; start with `#`, `@` or `*` to narrow it down.
- **Alt+↑/↓** moves to the previous or next room, **Alt+Shift+↑/↓** to the
  previous or next unread room (in other spaces too).
- **Esc** marks the room read and jumps to the newest message;
  **Shift+Esc** marks every room in the space read.
- **Ctrl+F** searches the room, **Ctrl+Shift+F** all chats,
  **Ctrl+Shift+I** opens the inbox, **Ctrl+Shift+L** your saved
  messages, **Alt+S** saves the message under the mouse, **Ctrl+,**
  opens Settings, **Ctrl+Shift+U** uploads a file, **Ctrl+Shift+D**
  collapses or expands the room list, **Ctrl+plus/minus/0** (or
  Ctrl+scroll) zooms the text size, and typing anywhere starts a message.
- **Ctrl+/** lists them all, along with the composer's formatting keys.
- Every shortcut above (and the formatting ones) can be changed in
  Settings > Keyboard shortcuts: click one, press the new keys, and save.
  Alternatives are allowed, a clash with another shortcut is shown and
  moved over on save, and each shortcut (or all of them) can go back to
  its default. Shortcuts are saved per device. The keys above are the
  defaults.

### Desktop window

- On Windows and Linux the app reopens where you left it: same position,
  size and maximized state. If that spot is no longer on a connected
  monitor, the window moves onto one. (On Linux under Wayland only the size
  and maximized state come back, since Wayland doesn't let apps place
  their own windows.)
- **Close to system tray** (Windows, Settings > App info, off by default):
  the close button hides dampchat to an icon in the notification area
  instead of quitting, so it keeps syncing and notifying. The tray icon
  carries the same unread/in-call badge as the taskbar button. Click it (or
  a notification) to bring the window back; right-click it for Open and
  Quit. Updates still quit the app for real.
- On Windows, launching dampchat again while it's running (Start menu,
  pinned icon) brings up the running window instead of opening a second
  copy.

### Foldables and dual-screen phones

- On a foldable opened up (Pixel Fold, Galaxy Z Fold, other Android
  foldables) or a dual-screen phone spanned across both screens (Surface
  Duo), the layout splits at the fold: the room list on one half and the
  open chat on the other, with nothing placed in a hinge gap. Members,
  search, the inbox, threads, media and room settings open in place of the
  room list, and Back returns to it.
- Menus, dialogs and bottom sheets open on one side of a hinge or a
  half-open fold, and on a spanned dual-screen phone other pages (Settings,
  sign-in) stay on one screen. Closing a foldable keeps the open chat.
- Try it on a desktop or web build with
  `--dart-define=SIMULATE_FOLD=fold` (a fold down the middle) or
  `--dart-define=SIMULATE_FOLD=hinge` (a 34 px hinge).

### Windows installer and updates

- Release builds include a Windows **installer** (per user, no admin
  prompt, Start menu entry).
- Installed copies **update themselves**: they check GitHub Releases every
  few hours, ask, then download, install and reopen the new version.
  Settings > App info > Updates has **Check now** and an automatic-check
  switch. See [docs/releases.md](docs/releases.md#windows-installer-and-updates).

### Linux AppImage and updates

- Release builds include a Linux **AppImage**: one file, no root needed.
  Run it from a folder you own and it adds itself to the app menu
  (Settings > App info > **Show in app menu** turns that off).
- It **updates itself** the same way as Windows: checks GitHub Releases,
  asks, swaps in the new AppImage and reopens. See
  [docs/releases.md](docs/releases.md#linux-appimage-and-updates).

### Notifications

- Notifications follow your account's **Matrix push rules**, which
  Settings > Notifications edits (they're shared with other clients). They
  are grouped per room, with a **Mark as read** action.
- **Background push** on Android through Firebase or UnifiedPush (ntfy,
  Sunup or any installed distributor), and on iOS straight through APNs
  (TestFlight builds), even when the app was swiped away. Pushes carry only
  event IDs; the app fetches and decrypts the message on the device. On
  iOS a notification extension fetches and decrypts the message while the
  app is closed, with room keys the app shares through the keychain while
  "Show message text" is on. Only a message in an encryption session that
  started while the app wasn't running (rare: senders reuse one for up to
  100 messages or a week) still says "Encrypted message" until you open
  the app.
- While the app is running, Windows, Linux and web show notifications from
  sync.
- **Clicking a notification opens its room**, or its thread when the
  newest message is a thread reply, inside the space that room belongs to
  (it wins over Settings > Startup). On Windows and Linux it also brings the
  window to the front (restoring it if minimized). On Windows a
  notification still in Notification Center after you closed the app
  starts the app and opens the room.
- **Taskbar badge** on Windows: the taskbar button gets a red count for
  mentions, direct messages and invites, a red dot for other unread
  messages (muted rooms never count), and a green phone while you're in a
  call. On Linux, docks that support unread counts (Ubuntu Dock, Dash to
  Dock, KDE Plasma, Plank) show the number of unread messages; run
  `install-desktop-entry.sh` from the app folder once so the dock can find
  dampchat. Linux has no dot or call icon. Settings > Notifications sets
  what the badge counts, or turns it off.
- **Notification sounds** (Settings > Notifications > Sound): pick one of
  12 bundled sounds (from the KDE Ocean and Oxygen sound themes, plus three
  made for dampchat), the system sound or none, hear each one, or upload
  your own (WAV, MP3, OGG, M4A...). Sounds play only for messages that
  notify, so muted rooms, your own messages and the open room stay quiet.
  Sources and licenses: [assets/sounds/CREDITS.md](assets/sounds/CREDITS.md).
  Where it works:
  - Android: the sound belongs to the notification channel, so it plays
    for background pushes too. Uploads are added to the phone's
    Notifications sounds (Android 10+; older versions use the system sound).
  - Windows, Linux, web: the app plays the sound itself while it's running
    (that is the only time these notify). Windows toasts can't play files
    from a non-Store app, so the toast itself is silent.
  - iOS: the app plays the sound while it's open; notifications that arrive
    by push while it's closed use the iOS sound.

See [docs/push-notifications.md](docs/push-notifications.md) for the setup,
including the Sygnal push gateway in [deploy/sygnal](deploy/sygnal).

### Video calls

- **Group video and voice calls** with MatrixRTC through LiveKit, compatible
  with Element Call, Element Web and Element X, with media encrypted in
  encrypted rooms, call reactions, and "end call for everyone" for
  moderators. See [docs/calls.md](docs/calls.md).
- **Screen sharing** in calls from Windows, Linux, desktop browsers,
  Android and iOS (through iOS's Screen Broadcast picker; TestFlight builds
  only, see [docs/releases.md](docs/releases.md#ios)), shown as its own
  tile; screens shared from Element Call show up the same way.
- **Floating call window**: leave the call screen and the call follows you
  in a small draggable window over every page, with mute and hang up
  buttons; tap it to go back.
- **Connection quality bars** on everyone's tile (green, amber, red), and
  "Reconnecting…" when your own connection drops. Tap the bars for the
  numbers: round trip time, packet loss, jitter and bitrate. dampchat users
  share their own measurements with the call; for anyone else (Element
  Call) you see the call server's rating and how their media reaches you.
- **Raise hand**: the hand button puts your hand up (Element Call
  compatible), tiles show each raised hand's place in the queue, and the
  "✋ N" chip lists everyone in the order they raised. Moderators can lower
  other people's hands.
- **Call settings in the call**: the gear button opens Voice & video
  (camera, microphone, speakers, noise suppression, echo cancellation,
  automatic volume) and changes apply to the call right away.
- **Side panel call** on wide windows: "Move to side panel" docks the call
  right of the chat so you can read and write messages while you talk;
  "Full screen" brings it back.
- **Chat beside the full-screen call**: the chat button in the call header
  opens the room's messages and composer next to the big call view.
- **Reaction sounds**: call reactions and raised hands play the same sounds
  as Element Call (a bark for 🐶, applause for 👏). Set how loud they are,
  or turn them off, in Settings > Voice & video or the call's gear button.
- **Speaking highlight**: a person's tile lights up green whenever any
  sound from them comes through, however quiet, measured on your device.
- **Headset mute button**: muting from a Bluetooth or USB headset mutes
  you in the call, and muting in the app mutes the headset too, on Windows
  (the microphone's mute switch), Android (the mute key and headset
  play/pause or hook buttons) and iOS 17+ (AirPods and Beats mute
  gestures). Turn it off in Settings > Voice & video.
- **Settings before joining**: the gear on the pre-join screen opens Voice
  & video, and a camera picked there shows in the preview straight away.
- **Speaker or earpiece** on phones, switchable in a call; the default is
  in Settings > Voice & video.
- **Ongoing call notification** on Android (for the whole call, call
  style, keeps the microphone and camera going in the background) and iOS
  (while the app is in the background), with Mute/Unmute and Leave
  buttons; tapping it opens the call.
- **Settings > Voice & video**: pick and test your camera, microphone and
  speakers (level meter, "Hear yourself"), noise suppression, echo
  cancellation and automatic volume.

### Diagnostics (crash and error logs)

Settings > Diagnostics helps when something goes wrong. Nothing in it ever
leaves the device on its own: there's no telemetry or crash upload, and the
user decides whether to copy or save it and who to send it to.

- **Last crash**: the most recent uncaught Dart error or Flutter framework
  error, with its call stack, kept across restarts. Copy it or dismiss it.
- **Diagnostic log**: app start, foreground/background, sign in/out, what
  animated or GPU-heavy media is on screen (counts only, e.g. "Media on
  screen: 3 GIFs playing, 1 web embed", logged when it settles after a
  change, so a graphics driver crash can be matched to what was showing),
  and every warning and error the app or the Matrix SDK logs, in a rotating file
  of up to about 1 MB in the app's support folder (`logs/dampchat.log`). On
  the web the log only lasts until the tab closes. **Detailed logging** adds
  the SDK's debug lines while reproducing a problem; **Keep a diagnostic
  log** turns the file off (and deletes it).
- **Copy / Save diagnostic report**: version, platform, last crash and log
  as one text file or clipboard text, ready for a bug report.
- **No user content**: every line is redacted before it's written. User,
  room and event IDs, aliases, emails, URLs, hostnames, IPs, tokens, keys,
  device IDs, home folder names and quoted text (Flutter quotes widget text
  in errors) become placeholders such as `@user` or `<url>`, and only the
  first line of an exception message is kept.
- **Native crashes**: Android notes Java/Kotlin crashes with their stack
  and, on Android 11+, native crashes and "app not responding" (with the
  main thread's stack) from the system's exit records. Windows notes
  access violations, aborts and other unhandled native exceptions with the
  module and offsets of the crashing stack, plus the build that crashed,
  the crashing module's file version (e.g. the graphics driver's), whether
  it was the window thread, and the last sleep/wake or display on/off
  change before it. Both show up as the last crash on the next start.
- **Not covered**: native crashes on iOS, Linux and macOS (only Dart and
  Flutter errors are caught there), crashes inside the web browser itself,
  a process killed by the OS for memory, and fail-fast exits on Windows
  that skip exception handlers.

## Not done yet

- Full-history search on web (no SQLite file there), and saving history
  while the app is closed (it only downloads while dampchat runs).
- Background push on Windows and web (they only notify while the app is
  running), and push for unsigned (sideloaded) iOS builds.
- Reordering list items by hand, and carrying a room's lists over when the
  room is upgraded to a new version.
- Code signing for the Windows installer (SmartScreen warns on the first
  install).
- Screen sharing from mobile browsers (they can't capture the screen) and
  from unsigned (sideloaded) iOS builds, which leave out the broadcast
  extension.
- Custom notification sounds for iOS pushes while the app is closed (needs
  a Notification Service Extension).
- iPhone Duo fold awareness: Flutter doesn't report the iPhone Duo's hinge
  yet, so on it dampchat uses its normal wide layout (full screen, no
  letterbox when built with the iOS 27.1 SDK) without splitting at the
  fold.

## Layout

```
lib/
  main.dart, app.dart   start the client, switch between login and home
  matrix/               Client and database setup
  auth/                 browser (OAuth) sign-in
  encryption/           verification, key backup, encryption settings
  home/                 space picker, room list, member panel, room actions
  pages/                login and room pages
  messages/             timeline, reactions, replies, pins, threads, receipts
  lists/                shared lists in rooms (docs/shared-lists.md)
  formatting/           Markdown to Matrix HTML and back
  media/                attachments, viewers, GIFs, music, YouTube, X/Reddit/Instagram embeds
  emotes/               MSC2545 image packs
  search/               message search and filters
  inbox/                mentions/replies inbox, saved for later
  profile/              your own profile page (name, picture, time zone, fields)
  rooms/                room and space settings, roles
  notifications/        local notifications and push
  calls/                MatrixRTC calls
  settings/             Settings screens; settings_registry.dart lists what Settings search finds
  diagnostics/          on-device log, crash capture and redaction (Settings > Diagnostics)
  share/                files and links shared from other apps, "Share to…" chat picker
  shortcuts/            keyboard shortcuts (custom bindings), quick switcher, help dialog
  widgets/              composer and shared widgets
docs/                   calls, push notifications, release builds, shared lists
deploy/sygnal/          push gateway config
web/pkg/                vodozemac wasm for the web build
```

## Running

Needs Flutter 3.50 or newer (built with 3.50.1, Dart 3.14).

```sh
flutter pub get
flutter run -d chrome      # or android, ios, windows, linux
flutter test
```

Optional features are switched on at build time with `--dart-define`:

| Define | Turns on |
|---|---|
| `KLIPY_API_KEY` | KLIPY GIF search in the composer (GIPHY needs no define: users add their own key in Settings) |
| `PUSH_GATEWAY_URL` | Firebase background push (needs a Sygnal gateway) |
| `LIVEKIT_SERVICE_URL` | Calls on homeservers that don't advertise a call server |

Platform notes:

- **Android / iOS**: the native vodozemac library is built from Rust by
  `flutter_vodozemac` (iOS with CocoaPods) or downloaded prebuilt (iOS with
  Swift Package Manager). A Rust toolchain may be needed the first time.
  Firebase push needs `google-services.json` / `GoogleService-Info.plist`.
- **Windows / Linux**: the SDK database uses `sqflite_common_ffi`.
  `flutter_vodozemac` is vendored in `third_party/` with a patched cargokit
  script for Windows. Linux builds need `libsecret-1-dev` (secure storage
  for the GIPHY key); at runtime a keyring such as GNOME Keyring or KWallet.
- **Web**: the database is IndexedDB. The vodozemac wasm in `web/pkg/` must
  match the `vodozemac` version in `pubspec.lock`. To refresh it:

  ```sh
  version=0.10.0
  curl -fsSLO "https://github.com/famedly/dart-vodozemac/releases/download/v${version}/vodozemac-web.zip"
  rm -rf web/pkg && unzip -q vodozemac-web.zip -d web/pkg && rm vodozemac-web.zip
  ```

  Encrypted calls in the browser also need `web/e2ee.worker.dart.js` (see
  [docs/calls.md](docs/calls.md)).

## Release builds

GitHub Actions builds run only when started by hand (**Actions > pick a
workflow > Run workflow**), except **TestFlight refresh**: a daily check on
a Linux runner that builds and uploads a new TestFlight build from `main`
when the newest one is 80 days old, so testers' builds never expire. **Release builds** builds Android, Windows,
Linux and iOS (signed and uploaded to TestFlight, plus an unsigned `.ipa`)
and publishes them on the Releases page. **Release builds (Android, Windows,
Linux)** does the same for just those three, without bumping the version.
Each platform also has its own
workflow whose output is attached to the run. Keys come from the "Release"
environment's secrets; see [docs/releases.md](docs/releases.md).

Versioning: every pull request bumps the PATCH version in `pubspec.yaml`
(`1.0.0+0` -> `1.0.1+0`). Each **Release builds** run bumps MINOR and resets
PATCH (`1.0.1` -> `1.1.0`), commits that to `main`, and builds from it. CI
sets the store build number itself (minutes since 2026-01-01), so the
`+build` part stays `+0`. Details in
[docs/releases.md](docs/releases.md#versioning).

## Contributing and security

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build, test and send a pull
request. Please report security problems privately as described in
[SECURITY.md](SECURITY.md), not in a public issue.

## License

dampchat is free software under the GNU Affero General Public License,
version 3 or (at your option) any later version. See [LICENSE](LICENSE).

Third-party parts keep their own licenses:

- The Matrix Dart SDK (`matrix` package) and the vendored
  [`third_party/flutter_vodozemac`](third_party/flutter_vodozemac) are
  AGPL-3.0.
- The bundled JetBrains Mono and Noto Color Emoji fonts are under the SIL
  Open Font License ([assets/fonts](assets/fonts)).
- The bundled notification sounds are CC0 1.0, CC BY-SA 4.0 or
  LGPL-3.0-or-later; sources and credits are in
  [assets/sounds/CREDITS.md](assets/sounds/CREDITS.md).
