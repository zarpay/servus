// Design philosophy: Citadel Atlas — editorial brutalism with archival warmth, asymmetrical emphasis, and technical clarity.
import { defineComponent, h } from 'vue';
import { useData } from 'vitepress';
import DefaultTheme from 'vitepress/theme';
import './custom.css';

// The default layout, with a banner on top when these are not the docs for
// the latest release. See ../versions.ts.
const Layout = defineComponent({
  setup() {
    const { theme } = useData();

    return () => {
      const notice = theme.value.versionNotice;
      if (!notice) return h(DefaultTheme.Layout);

      return h(DefaultTheme.Layout, null, {
        'layout-top': () =>
          h('div', { class: 'version-notice', role: 'note' }, [
            h('span', notice.text),
            h('a', { href: notice.link }, notice.linkText),
          ]),
      });
    };
  },
});

export default { extends: DefaultTheme, Layout };
