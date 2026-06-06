# MODRIX Display Tester

Samostatný Windows nástroj pro test zákaznických displejů mimo hlavní MODRIX POS.

## Build

```powershell
.\tool\build_windows.ps1
```

Výstup:

```text
build\dist\modrix_display_tester_windows
```

Na pokladnu zkopírujte celou složku a spusťte:

```text
modrix_display_tester.exe
```

## Co tester umí

- najít dostupné COM porty na Windows,
- odeslat testovací zprávu na serial/COM, TCP nebo USB/soubor,
- otestovat protokoly `cd5220`, `raw_text`, `raw_0x01`, `raw_0x0C`,
- otestovat kódování `ascii`, `cp852`, `cp437`,
- poslat samostatný test české diakritiky pro ověření CP852,
- poslat vzor platby v cizí měně a uvítací text,
- zobrazit HEX bajty, které se skutečně posílají do displeje.
