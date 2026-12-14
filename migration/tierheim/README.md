# Tierheim-Altbestand (nur für die Migration)

Diese Dateien stammen aus dem alten Tierheim-Framework (Stand Tag `tierheim-final`) und werden nur noch für die einmalige Übernahme gebraucht:

| Datei | Wofür |
| --- | --- |
| `catalog.json` | Eingabe für `Import-SWDistTierheimCatalog` (Deployment Groups → Kategorien, Ring-Versionen → Zuweisungen) |
| `client.sample.json` | Beispiel für `Get-SWDistTierheimClientMapping` |

Den kompletten alten Stand (Bereichsordner, AdminWeb, alter Agent) gibt es weiter über den Tag:

```powershell
git checkout tierheim-final        # nur ansehen, danach: git checkout master
```

Nach abgeschlossener Migration kann dieser Ordner gelöscht werden.
