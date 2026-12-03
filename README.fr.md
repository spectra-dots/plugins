# Plugins spectra-dots

> 🇬🇧 [English version](README.md)

Plugins Noctalia v5 (Luau) pour [spectra-dots](https://github.com/spectra-dots/spectra-dots). Ce dépôt est une **source de plugins Noctalia** : un `catalog.toml` et un plugin par dossier.

| Plugin | Contenu |
|---|---|
| `spectra-dots/spectra-dots` | centre de contrôle Spectra : bouton de barre (molette = disposition), fenêtre avec disposition du workspace, variante de palette, thème, profil de raccourcis, emplacements des menus, couleurs des applis et snippets ; fournisseur du lanceur `/s` pour les snippets |

## Utilisation

`install.sh` du dépôt principal ajoute cette source. À la main :

```sh
noctalia msg plugins source add spectra-dots git https://github.com/spectra-dots/plugins.git
noctalia msg plugins enable spectra-dots/spectra-dots
```

Le plugin appelle la CLI spectra-dots (`~/.local/bin/spectra-dots`). Détails : [docs/fr/plugins.md](https://github.com/spectra-dots/spectra-dots/blob/main/docs/fr/plugins.md).

## Licence

MIT, voir [LICENSE](LICENSE).
