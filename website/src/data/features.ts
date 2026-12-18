// One source for every feature claim on the site. Keep it true to the app.

export interface Feature { title: string; body: string }
export interface FeatureGroup { id: string; name: string; summary: string; items: Feature[] }

/** Shown on the home page. */
export const topFeatures: Feature[] = [
  { title: 'A timer that stays out of the way', body: 'A small floating timer in four styles, or tucked beside the notch on a MacBook. Drag it anywhere, even half off the screen. It never takes focus from what you’re typing.' },
  { title: 'A session for each kind of work', body: 'Coding, Math, a passion project: each with its own length and color. Start any of them from anywhere with ⌃⌥1 to ⌃⌥9.' },
  { title: 'Progress you can see, kept on your Mac', body: 'Today’s focus time, your streak and the last seven days, broken down by session type. Export it as CSV whenever you like.' },
  { title: 'Sound without downloads', body: 'Soft rain, crickets at night, a ticking clock or brown noise, generated on your Mac while you work. Nothing to stream.' },
];

export const featureGroups: FeatureGroup[] = [
  {
    id: 'auto-start', name: 'Auto-start', summary: 'Sessions begin when the work does, not when you remember.',
    items: [
      { title: 'Starts when you open your AI tools', body: 'Claude, ChatGPT, Codex and Gemini, as apps or at claude.ai, chatgpt.com and gemini.google.com. A session starts the moment one comes to the front.' },
      { title: 'Your own triggers', body: 'Add any app or website that means work to you, such as perplexity.ai or your editor.' },
      { title: 'A sensible cool-down', body: 'After a session ends or you stop one, Flowlet waits 15 minutes before starting another on its own. You choose the length.' },
      { title: 'Opens when you log in', body: 'One switch keeps Flowlet running in the menu bar, so auto-start is always ready.' },
    ],
  },
  {
    id: 'blocker', name: 'Blocker', summary: 'The feeds stay closed for as long as the session runs.',
    items: [
      { title: 'Sites blocked in the browsers you use', body: 'Safari, Chrome, Brave, Edge, Arc and Vivaldi. Instagram and Facebook are on the list from the start; add any site you like.' },
      { title: 'Distracting apps hidden', body: 'Pick apps that get hidden whenever they come forward during focus.' },
      { title: 'Pausing isn’t an exit', body: 'A paused session still blocks. Only a finished session, a break or an allowed pass opens the feeds again.' },
      { title: 'Allowed passes', body: 'Three 15-minute passes a day by default, for the times you really need a class group or a message. The pass link waits six seconds before it works.' },
      { title: 'A block page that helps', body: 'Instead of an error, you get the time left, how far through the session you are, a quote, and a Back to work button that closes the tab.' },
      { title: 'Quotes from people who did the work', body: 'Seneca, Marcus Aurelius, Epictetus, Paul Graham and others, all real and attributed. Add your own reminders, or switch quotes off.' },
    ],
  },
  {
    id: 'strict', name: 'Strict mode', summary: 'Leaving a session is possible, just never a reflex.',
    items: [
      { title: '15 seconds to change your mind', body: 'Quit, skip or reset during focus and Flowlet asks you to wait 15 seconds, then confirm that you’re ending the session early.' },
      { title: 'Force quit doesn’t work either', body: 'If Flowlet is force-quit mid-session, it reopens within seconds and picks up exactly where it was.' },
      { title: 'Settings locked while you focus', body: 'The blocker can’t be switched off and sites can’t be removed until the session ends. You can still add sites.' },
      { title: 'Never in the way of your Mac', body: 'Logging out, restarting and shutting down always go through.' },
    ],
  },
  {
    id: 'timer', name: 'Timer', summary: 'A focus timer that keeps time properly and stays small.',
    items: [
      { title: 'Focus and break cycles', body: 'Focus, short break and long break, with a long break after every few sessions. Breaks and the next session can start on their own.' },
      { title: 'Session types', body: 'Name them, color them, give them an icon and their own lengths. Start any of the first nine with ⌃⌥1 to ⌃⌥9.' },
      { title: 'Keyboard first', body: '⌃⌥Space starts or pauses, ⌃⌥F shows or hides the timer, and ⌃⌥, opens Settings, from any app.' },
      { title: 'Keeps time through sleep', body: 'The countdown is worked out from when the session ends, so closing the lid doesn’t throw it off.' },
    ],
  },
  {
    id: 'looks', name: 'On your screen', summary: 'Visible enough to keep you honest, quiet enough to ignore.',
    items: [
      { title: 'Four floating styles', body: 'Capsule, ring, pill or minimal. Progress fills the background or traces the border.' },
      { title: 'Make it yours', body: 'An SF Symbol, an emoji or your own image as the icon. Your own colors, size and opacity. Liquid Glass on macOS 26.' },
      { title: 'Notch timer', body: 'On MacBooks with a notch, the timer can sit beside the camera, showing your icon or the session name. Hover for controls.' },
      { title: 'Menu bar', body: 'Start, pause and switch sessions from the menu bar, with the time left next to the icon if you want it.' },
    ],
  },
  {
    id: 'signals', name: 'Sound and signals', summary: 'Know when to start, and know when you’re done.',
    items: [
      { title: 'Ambient sound', body: 'Soft rain, crickets at night, a ticking clock or brown noise, generated live on your Mac. Optional during breaks.' },
      { title: 'A clear finish', body: 'A chime of your choice, a notification, and one soft glow around the edge of the screen when a focus session ends.' },
    ],
  },
  {
    id: 'progress', name: 'Progress and privacy', summary: 'Your history is yours, and it stays on your Mac.',
    items: [
      { title: 'Progress at a glance', body: 'Focus time today, your current streak, all-time total, the last seven days, and a breakdown by session type.' },
      { title: 'Export or erase', body: 'Save everything as CSV, or delete it in one click.' },
      { title: 'Nothing leaves your Mac', body: 'No account, no servers, no analytics. Settings and history live in your user folder.' },
      { title: 'Light on your battery', body: 'About 1% of one CPU core while a session runs and around 24 MB of memory.' },
      { title: 'Open source', body: 'MIT licensed. Read the code, change it, or build it yourself.' },
    ],
  },
];
