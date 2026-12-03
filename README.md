# spectra-dots plugins

> 🇫🇷 [Version française](README.fr.md)

Noctalia v5 plugins (Luau) for [spectra-dots](https://github.com/spectra-dots/spectra-dots). This repository is a **Noctalia plugin source**: a `catalog.toml` and one plugin per directory.

| Plugin | Content |
|---|---|
| `spectra-dots/spectra-dots` | Spectra control center: bar button (scroll = layout), window with workspace layout, palette variant, theme, keymap profile, key menu slots, app theming and snippets; launcher provider `/s` for snippets |

## Use

`install.sh` of the main repository adds this source. By hand:

```sh
noctalia msg plugins source add spectra-dots git https://github.com/spectra-dots/plugins.git
noctalia msg plugins enable spectra-dots/spectra-dots
```

The plugin calls the spectra-dots CLI (`~/.local/bin/spectra-dots`). Details: [docs/en/plugins.md](https://github.com/spectra-dots/spectra-dots/blob/main/docs/en/plugins.md).

## License

MIT, see [LICENSE](LICENSE).
