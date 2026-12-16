import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';

const base = '/autojump-windows';

export default defineConfig({
  site: 'https://zoeywoohoo.github.io',
  base,
  integrations: [
    starlight({
      title: 'autojump-windows',
      description:
        'A fast, Rust-powered autojump alternative for Windows PowerShell 5.1 and PowerShell 7.',
      logo: {
        src: './src/assets/logo.svg',
        alt: 'autojump-windows',
      },
      favicon: '/favicon.svg',
      customCss: ['./src/styles/custom.css'],
      head: [
        {
          tag: 'link',
          attrs: {
            rel: 'stylesheet',
            href: `${base}/fonts/lxgw-wenkai-gb/font.css`,
          },
        },
      ],
      editLink: {
        baseUrl:
          'https://github.com/ZoeyWoohoo/autojump-windows/edit/main/site/',
      },
      social: [
        {
          icon: 'github',
          label: 'GitHub',
          href: 'https://github.com/ZoeyWoohoo/autojump-windows',
        },
      ],
      defaultLocale: 'root',
      locales: {
        root: {
          label: 'English',
          lang: 'en',
        },
        'zh-cn': {
          label: '简体中文',
          lang: 'zh-CN',
        },
      },
      sidebar: [
        {
          label: 'Getting started',
          translations: { 'zh-CN': '开始使用' },
          items: [
            {
              label: 'Overview',
              translations: { 'zh-CN': '概览' },
              slug: 'docs',
            },
            {
              label: 'Installation',
              translations: { 'zh-CN': '安装' },
              slug: 'docs/installation',
            },
          ],
        },
        {
          label: 'Guide',
          translations: { 'zh-CN': '使用指南' },
          items: [
            {
              label: 'Usage',
              translations: { 'zh-CN': '使用方法' },
              slug: 'docs/usage',
            },
            {
              label: 'Data and configuration',
              translations: { 'zh-CN': '数据与配置' },
              slug: 'docs/configuration',
            },
            {
              label: 'Uninstall',
              translations: { 'zh-CN': '卸载' },
              slug: 'docs/uninstall',
            },
            {
              label: 'FAQ',
              translations: { 'zh-CN': '常见问题' },
              slug: 'docs/faq',
            },
          ],
        },
      ],
    }),
  ],
});
