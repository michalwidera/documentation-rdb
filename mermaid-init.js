// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

(() => {
    const darkThemes = ['ayu', 'navy', 'coal'];
    const root = document.documentElement;
    const isDarkTheme = () => darkThemes.some((name) => root.classList.contains(name));

    let lastThemeWasDark = isDarkTheme();
    const theme = lastThemeWasDark ? 'dark' : 'default';

    if (typeof mermaid !== 'undefined') {
        mermaid.initialize({ startOnLoad: true, theme });
    }

    // Simplest way to make mermaid re-render the diagrams in the new theme is via refreshing the page.
    // Observe <html class="..."> instead of hardcoded theme button IDs so mdBook 0.5+ (mdbook-theme-*),
    // Auto (default_theme), and OS prefers-color-scheme changes all work without errors.
    const observer = new MutationObserver(() => {
        const currentThemeIsDark = isDarkTheme();
        if (currentThemeIsDark !== lastThemeWasDark) {
            lastThemeWasDark = currentThemeIsDark;
            if (document.querySelector('.mermaid')) {
                window.location.reload();
            }
        }
    });

    observer.observe(root, { attributes: true, attributeFilter: ['class'] });
})();
