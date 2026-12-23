# Cartes CARTO

La configuration locale est dans `carto.local.json`. Ce fichier est ignoré par Git.
Le panneau admin la lit lors de `npm run dev` et `npm run build` depuis `gmh_vtc_admin`.

Pour lancer les applications Flutter avec CARTO depuis la racine du projet

```powershell
.\flutter-carto.ps1 client run
.\flutter-carto.ps1 chauffeur run
```

Pour préparer les futures versions Android

```powershell
.\flutter-carto.ps1 client build appbundle --release
.\flutter-carto.ps1 chauffeur build appbundle --release
```

Les versions déjà installées doivent être reconstruites pour utiliser la nouvelle configuration.
Le style est choisi par l’application selon le thème clair ou sombre.
