export type Lang = 'en' | 'zh';

export type TerminalLine =
  | { type: 'command'; prompt: string; command: string }
  | { type: 'output'; text: string }
  | { type: 'cursor'; prompt: string };

export interface LandingContent {
  metaTitle: string;
  metaDescription: string;
  nav: { docs: string; install: string; github: string; language: string };
  themeLabel: string;
  hero: {
    eyebrow: string;
    titleLead: string;
    titleAccent: string;
    body: string;
    primary: string;
    secondary: string;
    terminalTitle: string;
    terminal: TerminalLine[];
    chips: string[];
  };
  features: {
    eyebrow: string;
    title: string;
    body: string;
    items: { title: string; body: string }[];
  };
  showcase: {
    eyebrow: string;
    title: string;
    body: string;
    terminalTitle: string;
    terminal: TerminalLine[];
    commands: { command: string; body: string }[];
  };
  quickstart: {
    eyebrow: string;
    title: string;
    body: string;
    copy: string;
    copied: string;
    cards: { name: string; code: string; note: string }[];
    note: string;
    more: string;
  };
  docs: {
    eyebrow: string;
    title: string;
    body: string;
    cards: { title: string; body: string; href: string }[];
  };
  footer: {
    tagline: string;
    docs: string;
    github: string;
    releases: string;
    license: string;
    licenseName: string;
  };
}

const sharedCommands = {
  cdLong: 'cd C:\\work\\services\\customer-notification-service',
  jumpOutput: 'C:\\work\\services\\customer-notification-service',
  choco: [
    'choco install autojump-windows',
    '. "$env:ChocolateyInstall\\lib\\autojump-windows\\tools\\autojump-windows-init.ps1"',
  ].join('\n'),
  scoop: [
    'scoop bucket add autojump-windows https://github.com/ZoeyWoohoo/autojump-windows',
    'scoop install autojump-windows/autojump-windows',
    '. "$HOME\\scoop\\apps\\autojump-windows\\current\\autojump-windows-init.ps1"',
  ].join('\n'),
};

const sharedShowcaseTerminal: TerminalLine[] = [
  { type: 'command', prompt: 'PS C:\\Users\\you>', command: 'j notification' },
  { type: 'output', text: `→ ${sharedCommands.jumpOutput}` },
  {
    type: 'command',
    prompt: 'PS C:\\...\\customer-notification-service>',
    command: 'jc config',
  },
  {
    type: 'output',
    text: `→ ${sharedCommands.jumpOutput}\\config`,
  },
  {
    type: 'command',
    prompt: 'PS C:\\...\\config>',
    command: 'j project<Tab>',
  },
  { type: 'output', text: '→ C:\\work\\services\\project-portal' },
  { type: 'cursor', prompt: 'PS C:\\...\\project-portal>' },
];

export const landingContent: Record<Lang, LandingContent> = {
  en: {
    metaTitle: 'autojump-windows — Fast directory jumping for Windows PowerShell',
    metaDescription:
      'A fast, Rust-powered autojump alternative for Windows PowerShell 5.1 and PowerShell 7 with native Tab completion and no background daemon.',
    nav: {
      docs: 'Docs',
      install: 'Install',
      github: 'GitHub',
      language: '中文',
    },
    themeLabel: 'Toggle color theme',
    hero: {
      eyebrow: 'RUST · WINDOWS POWERSHELL 5.1 & 7',
      titleLead: 'Jump back to any directory.',
      titleAccent: 'A few keywords is all it takes.',
      body: 'autojump-windows learns the directories you visit and jumps you back with j, jc, jo, and jco. Built in Rust with a tiny static PowerShell integration, native Tab completion, and no background daemon.',
      primary: 'Read the docs',
      secondary: 'View on GitHub',
      terminalTitle: 'Windows PowerShell',
      terminal: [
        { type: 'command', prompt: 'PS C:\\>', command: sharedCommands.cdLong },
        {
          type: 'command',
          prompt: 'PS C:\\...\\customer-notification-service>',
          command: 'cd ~',
        },
        { type: 'command', prompt: 'PS C:\\Users\\you>', command: 'j notification' },
        { type: 'output', text: `→ ${sharedCommands.jumpOutput}` },
        {
          type: 'cursor',
          prompt: 'PS C:\\...\\customer-notification-service>',
        },
      ],
      chips: [
        'PowerShell 5.1 & 7',
        'Windows x64',
        'No runtime',
        'No daemon',
      ],
    },
    features: {
      eyebrow: 'WHY IT FEELS INSTANT',
      title: 'Built to stay out of your way.',
      body: 'From initialization to jump, the overhead stays small so your terminal stays responsive.',
      items: [
        {
          title: 'Instant shell startup',
          body: 'Loading the integration script defines j, jc, jo, and jco without launching the backend or reading history.',
        },
        {
          title: 'Native Rust core',
          body: 'A single executable handles matching, weights, and history. No extra runtime and no background process.',
        },
        {
          title: 'Native Tab completion',
          body: 'Cycle full-path candidates for j, jc, jo, and jco, including paths with spaces, Unicode, apostrophes, and brackets.',
        },
        {
          title: 'Smart matching',
          body: 'Trailing directory names, smartcase, and quadratic autojump weights help the right directory rise to the top.',
        },
      ],
    },
    showcase: {
      eyebrow: 'SEE IT IN ACTION',
      title: 'From a 70-character path to one keyword.',
      body: 'Visit a directory normally, then jump straight back from anywhere. Every prompt records your current directory while preserving your existing prompt and $LASTEXITCODE.',
      terminalTitle: 'Windows PowerShell',
      terminal: sharedShowcaseTerminal,
      commands: [
        { command: 'j project', body: 'Jump to any matching directory.' },
        {
          command: 'jc project',
          body: "Search only the current directory's descendants.",
        },
        {
          command: 'jo project',
          body: 'Open a match in File Explorer without changing location.',
        },
        {
          command: 'j project<Tab>',
          body: 'Cycle through full-path completion candidates.',
        },
      ],
    },
    quickstart: {
      eyebrow: 'QUICK START',
      title: 'Up and running in one line.',
      body: 'Install with Chocolatey or Scoop, then add the loading line to $PROFILE after prompt or theme initialization.',
      copy: 'Copy',
      copied: 'Copied',
      cards: [
        {
          name: 'Chocolatey',
          code: sharedCommands.choco,
          note: 'For the default Chocolatey install location, run the install command from an elevated PowerShell.',
        },
        {
          name: 'Scoop',
          code: sharedCommands.scoop,
          note: 'Add the project bucket once before installing the package.',
        },
      ],
      note: 'WinGet submission is awaiting approval. Manual installation, execution policy, and building from source are covered in the docs.',
      more: 'More installation options',
    },
    docs: {
      eyebrow: 'DOCUMENTATION',
      title: 'Everything you need to get going.',
      body: 'Browse setup, daily usage, configuration, and cleanup guides by topic.',
      cards: [
        {
          title: 'Overview',
          body: 'What the tool does, its core features, and where to start.',
          href: 'docs/',
        },
        {
          title: 'Installation',
          body: 'Requirements, package managers, manual setup, execution policy, and source builds.',
          href: 'docs/installation/',
        },
        {
          title: 'Usage',
          body: 'Commands, Tab completion, matching rules, and how weights are calculated.',
          href: 'docs/usage/',
        },
        {
          title: 'Data and configuration',
          body: 'History location, environment variables, imports, and concurrency behavior.',
          href: 'docs/configuration/',
        },
        {
          title: 'Uninstall',
          body: 'Remove the profile line and clean up each installation method safely.',
          href: 'docs/uninstall/',
        },
        {
          title: 'FAQ',
          body: 'Startup, history, matching, script blocking, and other common questions.',
          href: 'docs/faq/',
        },
      ],
    },
    footer: {
      tagline: 'Rust-powered directory jumping for Windows PowerShell.',
      docs: 'Docs',
      github: 'GitHub',
      releases: 'Releases',
      license: 'License',
      licenseName: 'GPL-3.0-or-later',
    },
  },
  zh: {
    metaTitle: 'autojump-windows — 轻快的 Windows PowerShell 目录跳转工具',
    metaDescription:
      '用 Rust 编写、面向 Windows PowerShell 5.1 与 PowerShell 7 的 autojump 替代工具，提供原生 Tab 补全，没有后台常驻进程。',
    nav: {
      docs: '文档',
      install: '安装',
      github: 'GitHub',
      language: 'English',
    },
    themeLabel: '切换颜色主题',
    hero: {
      eyebrow: 'RUST · WINDOWS POWERSHELL 5.1 & 7',
      titleLead: '回到任意目录。',
      titleAccent: '只需几个关键词。',
      body: 'autojump-windows 会学习你访问过的目录，用 j、jc、jo 和 jco 带你快速跳回。它使用 Rust 编写，搭配轻量的静态 PowerShell 集成脚本，提供原生 Tab 补全，没有后台常驻进程。',
      primary: '阅读文档',
      secondary: '查看 GitHub',
      terminalTitle: 'Windows PowerShell',
      terminal: [
        { type: 'command', prompt: 'PS C:\\>', command: sharedCommands.cdLong },
        {
          type: 'command',
          prompt: 'PS C:\\...\\customer-notification-service>',
          command: 'cd ~',
        },
        { type: 'command', prompt: 'PS C:\\Users\\you>', command: 'j notification' },
        { type: 'output', text: `→ ${sharedCommands.jumpOutput}` },
        {
          type: 'cursor',
          prompt: 'PS C:\\...\\customer-notification-service>',
        },
      ],
      chips: [
        'PowerShell 5.1 & 7',
        'Windows x64',
        '无需额外运行时',
        '无常驻后台',
      ],
    },
    features: {
      eyebrow: '为什么它很快',
      title: '安静地待在后台，不拖慢终端。',
      body: '从加载到跳转都尽量轻量，把时间留给你的命令。',
      items: [
        {
          title: '提示符启动无负担',
          body: '加载集成脚本只定义 j、jc、jo 和 jco，不会启动后端，也不会读取历史。',
        },
        {
          title: '原生 Rust 核心',
          body: '单个可执行文件完成匹配、权重和历史的处理，无需额外运行时，也没有后台进程。',
        },
        {
          title: '原生 Tab 补全',
          body: '为 j、jc、jo 和 jco 循环切换完整路径候选，支持包含空格、中文、单引号和方括号的路径。',
        },
        {
          title: '聪明的匹配',
          body: '末尾目录名优先、smartcase 和 autojump 的平方权重，让常用目录更容易排在前面。',
        },
      ],
    },
    showcase: {
      eyebrow: '实际效果',
      title: '从七十个字符的路径，到一个关键词。',
      body: '正常访问目录，之后就能从任何位置直接跳回。每次提示符都会记录当前目录，同时保留你已有的提示符和 $LASTEXITCODE。',
      terminalTitle: 'Windows PowerShell',
      terminal: sharedShowcaseTerminal,
      commands: [
        { command: 'j project', body: '跳转到任意匹配的目录。' },
        { command: 'jc project', body: '只在当前目录的子孙目录中查找。' },
        {
          command: 'jo project',
          body: '在资源管理器中打开匹配目录，不改变当前位置。',
        },
        {
          command: 'j project<Tab>',
          body: '循环切换完整路径候选。',
        },
      ],
    },
    quickstart: {
      eyebrow: '快速开始',
      title: '一行命令，立刻上手。',
      body: '通过 Chocolatey 或 Scoop 安装后，把加载行添加到 $PROFILE 中提示符或主题初始化之后。',
      copy: '复制',
      copied: '已复制',
      cards: [
        {
          name: 'Chocolatey',
          code: sharedCommands.choco,
          note: '使用默认安装目录时，请在管理员 PowerShell 中运行安装命令。',
        },
        {
          name: 'Scoop',
          code: sharedCommands.scoop,
          note: '首次安装前先添加本项目的 bucket，再安装软件包。',
        },
      ],
      note: 'WinGet 收录申请正在等待审核。文档还包含手动安装、执行策略和源码构建说明。',
      more: '查看全部安装方式',
    },
    docs: {
      eyebrow: '文档',
      title: '需要的内容都在这里。',
      body: '从首次安装到卸载清理，按主题查阅使用说明。',
      cards: [
        {
          title: '概览',
          body: '工具定位、核心特性与文档入口。',
          href: 'zh-cn/docs/',
        },
        {
          title: '安装',
          body: '环境要求、包管理器、手动安装、执行策略与源码构建。',
          href: 'zh-cn/docs/installation/',
        },
        {
          title: '使用方法',
          body: '命令、Tab 补全、匹配规则与权重计算方式。',
          href: 'zh-cn/docs/usage/',
        },
        {
          title: '数据与配置',
          body: '历史位置、环境变量、导入与并发行为。',
          href: 'zh-cn/docs/configuration/',
        },
        {
          title: '卸载',
          body: '移除 profile 加载行，并按安装方式干净卸载。',
          href: 'zh-cn/docs/uninstall/',
        },
        {
          title: '常见问题',
          body: '启动、历史、匹配、脚本拦截等常见问题。',
          href: 'zh-cn/docs/faq/',
        },
      ],
    },
    footer: {
      tagline: '用 Rust 编写、面向 Windows PowerShell 的目录跳转工具。',
      docs: '文档',
      github: 'GitHub',
      releases: '发布版本',
      license: '许可证',
      licenseName: 'GPL-3.0-or-later',
    },
  },
};
