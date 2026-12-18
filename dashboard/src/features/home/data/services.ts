import { Hotkey } from '../../common/hotkey/hotkey.ts'
import { HomeCategory } from './services.types.ts'
import { ServiceIcon } from './service.icon.ts'
import { tailnetUrl } from '../../../app/config/tailnet.ts'

export const HOME_CATEGORIES: HomeCategory[] = [
  {
    label: 'Free time',
    services: [
      {
        name: 'Hacker News',
        url: 'https://news.ycombinator.com',
        icon: ServiceIcon.HACKERNEWS,
        shortcut: Hotkey.SHIFT_Y,
      },
      {
        name: 'Medium',
        url: 'https://medium.com',
        icon: ServiceIcon.MEDIUM,
        shortcut: Hotkey.SHIFT_D,
      },
      {
        name: 'Substack',
        url: 'https://substack.com',
        icon: ServiceIcon.SUBSTACK,
      },
      {
        name: 'Reddit',
        url: 'https://reddit.com',
        icon: ServiceIcon.REDDIT,
        shortcut: Hotkey.SHIFT_R,
      },
      {
        name: 'Nyx',
        url: 'https://www.nyx.cz',
        icon: ServiceIcon.NYX,
        shortcut: Hotkey.SHIFT_X,
      },
      {
        name: 'Bluesky',
        url: 'https://bsky.app',
        icon: ServiceIcon.BLUESKY,
        shortcut: Hotkey.SHIFT_B,
      },
      { name: 'X', url: 'https://x.com', icon: ServiceIcon.X },
      {
        name: 'Polymarket',
        url: 'https://polymarket.com',
        icon: ServiceIcon.POLYMARKET,
        shortcut: Hotkey.SHIFT_E,
      },
      {
        name: 'Discord',
        url: 'https://discord.com/app',
        icon: ServiceIcon.DISCORD,
        shortcut: Hotkey.SHIFT_I,
      },
    ],
  },
  {
    label: 'LLM',
    services: [
      {
        name: 'Claude',
        url: 'https://claude.ai',
        icon: ServiceIcon.CLAUDE,
        tags: ['ai', 'code'],
        shortcut: Hotkey.SHIFT_C,
      },
      {
        name: 'Perplexity',
        url: 'https://perplexity.ai',
        icon: ServiceIcon.PERPLEXITY,
        tags: ['ai'],
        shortcut: Hotkey.SHIFT_P,
      },
      {
        name: 'Gemini',
        url: 'https://gemini.google.com',
        icon: ServiceIcon.GEMINI,
        tags: ['ai'],
        shortcut: Hotkey.SHIFT_G,
      },
      {
        name: 'NotebookLM',
        url: 'https://notebooklm.google.com',
        icon: ServiceIcon.NOTEBOOKML,
        tags: ['google', 'ai', 'voice'],
        shortcut: Hotkey.SHIFT_N,
      },
    ],
  },
  {
    label: 'Development',
    services: [
      {
        name: 'GitHub',
        url: 'https://github.com',
        icon: ServiceIcon.GITHUB,
        tags: ['code', 'dev'],
        shortcut: Hotkey.SHIFT_H,
      },
      {
        name: 'GitLab',
        url: 'https://gitlab.com',
        icon: ServiceIcon.GITLAB,
        tags: ['code', 'dev'],
        shortcut: Hotkey.SHIFT_L,
      },
      {
        name: 'Penpot',
        url: 'https://design.penpot.app',
        icon: ServiceIcon.PENPOT,
        tags: ['design'],
      },
      {
        name: 'Figma',
        url: 'https://figma.com',
        icon: ServiceIcon.FIGMA,
        tags: ['design'],
        shortcut: Hotkey.SHIFT_F,
      },
      {
        name: 'Photopea',
        url: 'https://www.photopea.com',
        icon: ServiceIcon.PHOTOPEA,
        tags: ['design'],
        shortcut: Hotkey.SHIFT_U,
      },
      {
        name: 'Grep',
        url: 'https://grep.app',
        icon: ServiceIcon.GREP_VERCEL,
        shortcut: Hotkey.SHIFT_W,
      },
      {
        name: 'Vaadin Docs',
        url: 'https://vaadin.com/docs',
        icon: ServiceIcon.VAADIN,
        tags: ['code', 'dev'],
      },
      {
        name: 'Azure DevOps',
        url: 'https://dev.azure.com',
        icon: ServiceIcon.AZURE_DEVOPS,
        tags: ['code', 'dev'],
      },
      {
        name: 'Better Stack',
        url: 'https://uptime.betterstack.com',
        icon: ServiceIcon.BETTERSTACK,
        shortcut: Hotkey.SHIFT_EIGHT,
      },
      {
        name: 'Supabase',
        url: 'https://supabase.com/dashboard/projects',
        icon: ServiceIcon.SUPABASE,
        tags: ['code', 'dev'],
      },
    ],
  },
  {
    label: 'Audio / Video',
    services: [
      {
        name: 'Discogs',
        url: 'https://www.discogs.com/mywantlist',
        icon: ServiceIcon.DISCOGS,
        iconWhiteBg: true,
        shortcut: Hotkey.SHIFT_V,
      },
      {
        name: 'YouTube Music',
        url: 'https://music.youtube.com',
        icon: ServiceIcon.YOUTUBE_MUSIC,
      },
      {
        name: 'YouTube',
        url: 'https://www.youtube.com/playlist?list=WL',
        icon: ServiceIcon.YOUTUBE,
        shortcut: Hotkey.SHIFT_THREE,
      },
      {
        name: 'Last.fm',
        url: 'https://www.last.fm/user/insuit',
        icon: ServiceIcon.LASTFM,
        shortcut: Hotkey.SHIFT_M,
      },
    ],
  },
  {
    label: 'Personal',
    services: [
      {
        name: 'Google Keep',
        url: 'https://keep.google.com',
        icon: ServiceIcon.GOOGLE_KEEP,
        shortcut: Hotkey.SHIFT_K,
      },
      {
        name: 'Google Calendar',
        url: 'https://calendar.google.com',
        icon: ServiceIcon.GOOGLE_CALENDAR,
        shortcut: Hotkey.SHIFT_A,
      },
      {
        name: 'Apple Notes',
        url: 'https://www.icloud.com/notes',
        icon: ServiceIcon.APPLE_NOTES,
        shortcut: Hotkey.SHIFT_J,
      },
      {
        name: 'Find My',
        url: 'https://www.icloud.com/find',
        icon: ServiceIcon.APPLE_FIND_MY,
      },
    ],
  },
  {
    label: 'Homelab',
    services: [
      {
        name: 'Grafana',
        url: tailnetUrl('grafana'),
        icon: ServiceIcon.GRAFANA,
        tags: ['telemetry', 'logs', 'metrics', 'nas', 'pollos'],
      },
      {
        name: 'Readeck',
        url: 'https://read.insuit.cz',
        icon: ServiceIcon.READECK,
        shortcut: Hotkey.SHIFT_Q,
      },
      {
        name: 'Eat',
        url: 'https://eat.insuit.cz',
        icon: ServiceIcon.MEALIE,
        shortcut: Hotkey.SHIFT_FOUR,
      },
      {
        name: 'Miniflux',
        url: 'https://rss.insuit.cz',
        icon: ServiceIcon.MINIFLUX,
      },
      {
        name: 'Music',
        url: 'https://music.insuit.cz',
        shortcut: Hotkey.SHIFT_FIVE,
      },
      {
        name: 'Forgejo',
        url: 'https://git.insuit.cz',
        icon: ServiceIcon.FORGEJO,
        shortcut: Hotkey.SHIFT_SIX,
      },
      {
        name: 'YT Archive',
        url: tailnetUrl('yt-archive'),
        icon: ServiceIcon.METUBE,
      },
      {
        name: 'Raspberry Connect',
        url: 'https://connect.raspberrypi.com',
        icon: ServiceIcon.RASPBERRY_CONNECT,
        shortcut: Hotkey.SHIFT_O,
      },
      {
        name: 'Cloudflare',
        url: 'https://dash.cloudflare.com',
        icon: ServiceIcon.CLOUDFLARE,
        tags: ['proxy', 'dns', 'vpn', 'tunnel', 'pages', 'redirect'],
        shortcut: Hotkey.SHIFT_SEVEN,
      },
      {
        name: 'Tailscale',
        url: 'https://login.tailscale.com/admin',
        icon: ServiceIcon.TAILSCALE,
        tags: ['vpn', 'wireguard', 'appletv', 'nas', 'pollos'],
      },
      {
        name: 'Pollos',
        url: 'https://pollos.cz',
        icon: ServiceIcon.POLLOS,
        tags: ['cluster', 'hp', 'mike', 'gus', 'walter', 'jesse', 'ci', 'git'],
      },
    ],
  },
  {
    label: 'Work',
    services: [
      {
        name: 'Slack',
        url: 'https://slack.com',
        icon: ServiceIcon.SLACK,
        shortcut: Hotkey.SHIFT_S,
      },
      {
        name: 'Toggl',
        url: 'https://track.toggl.com/timer',
        icon: ServiceIcon.TOGGL,
        shortcut: Hotkey.SHIFT_T,
      },
      {
        name: 'Fizzy',
        url: 'https://www.fizzy.do',
        icon: ServiceIcon.FIZZY,
        shortcut: Hotkey.SHIFT_Z,
      },
    ],
  },
]
