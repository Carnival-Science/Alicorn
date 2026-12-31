// @ts-check
import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';

const repository = 'https://github.com/Carnival-Science/Alicorn';

export default defineConfig({
  site: process.env.PUBLIC_SITE_URL || undefined,
  base: process.env.PUBLIC_BASE_PATH || undefined,
  trailingSlash: 'ignore',
  build: { format: 'directory' },
  server: { port: Number(process.env.PORT) || 4321 },
  integrations: [
    starlight({
      title: 'AliKit for Alicorn',
      description:
        'Alicorn’s reusable Odin components, with runnable examples, copyable source, and explicit contracts.',
      tagline: 'Included with Alicorn. Bring the parts that fit; keep your application policy.',
      favicon: '/favicon.svg',
      customCss: ['./src/styles/catalog.css'],
      editLink: { baseUrl: repository + '/edit/master/kit/website/' },
      lastUpdated: false,
      pagination: true,
      credits: false,
      disable404Route: true,
      social: [{ icon: 'github', label: 'GitHub', href: repository }],
      sidebar: [
        { label: 'Start here', items: [{ slug: '' }, { slug: 'components' }] },
        {
          label: 'Components',
          items: [
            { slug: 'components/command-palette' },
            { slug: 'components/tree-view' },
            { slug: 'components/icon-picker' },
            { slug: 'components/palette-parts' },
            { slug: 'components/radio-group' },
            { slug: 'components/progress' },
            { slug: 'components/segmented' },
            { slug: 'components/notices' },
            { slug: 'components/sidebar' },
            { slug: 'components/table' },
            { slug: 'components/menu' },
            { slug: 'components/data-grid' },
            { slug: 'components/dialog' },
            { slug: 'components/scroll-area' },
            { slug: 'components/number-field' },
            { slug: 'components/xy-pad' },
          ],
        },
        { label: 'Reference', items: [{ slug: 'authoring/layout-cookbook' }, { slug: 'manifest' }, { slug: 'compatibility' }] },
      ],
      head: [
        { tag: 'meta', attrs: { name: 'theme-color', content: '#0e1017' } },
      ],
    }),
  ],
});
