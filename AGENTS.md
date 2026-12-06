# Гайд для ИИ-агентов: как добавить питомца

Документ для агента, который добавляет нового питомца в OpenCode Pets. Всё ниже проверено на Petdex Desktop v0.10.x.

## Куда класть

Пакет питомца — это папка `pets\<slug>\` в модуле:

```
pets\<slug>\
  pet.json
  spritesheet.webp
```

Установленная копия живёт в `%USERPROFILE%\.petdex\pets\<slug>\`. Установщик `install.ps1` копирует все папки из `pets\` в эту папку и не трогает остальные.

`<slug>` — только строчные латинские буквы, цифры и дефис: `^[a-z0-9][a-z0-9-]*$`. Папка, `pet.json.id` и `active_pet` должны совпадать.

## pet.json

```json
{
  "id": "my-pet",
  "displayName": "My Pet",
  "description": "Короткое описание для каталога.",
  "spritesheetPath": "spritesheet.webp"
}
```

- `id` — тот же slug, что имя папки.
- `displayName` — как питомец называется в списке настроек.
- `description` — одна строка, необязательна.
- `spritesheetPath` — всегда `spritesheet.webp`, файл лежит рядом.

## Атлас: spritesheet.webp

- Формат: **настоящий WebP** (файл начинается с `RIFF....WEBP`), RGBA с прозрачностью. Petdex декодирует по содержимому, поэтому переименованный PNG не подойдёт и питомец не загрузится.
- Размер: **1536 × 1872** (8 столбцов × 9 строк), клетка **192 × 208**.
- Строки — состояния, в порядке Petdex: `idle`, `running-right`, `running-left`, `waving`, `jumping`, `failed`, `waiting`, `running`, `review`. Строка 0 (`idle`) видна в превью настроек.
- Столбцы — кадры анимации (8 штук). Кадр = `(col * 192, row * 208, 192, 208)`.
- Фон прозрачный, персонаж вписан в клетку с полями; не рисуйте поверх соседних клеток.

Собрать атлас из одной статичной картинки (статичный питомец):

1. Создать холст 1536×1872 с прозрачным фоном.
2. Вписать исходник в каждую из 72 клеток по центру (масштаб `min(192/w, 208/h)`), без обрезки.
3. Сохранить PNG и сконвертировать в WebP без потерь: `tools\cwebp.exe -quiet -lossless -q 100 -alpha_q 100 -o spritesheet.webp atlas.png`.
4. Проверить, что файл открывается `tools\dwebp.exe` и имеет размер 1536×1872.

Готовая реализация — функция `Build-Atlas` и `Apply-PngPath` в `settings.ps1`; можно переиспользовать её, а не писать заново.

## Установка и активация

1. Скопировать папку питомца в `%USERPROFILE%\.petdex\pets\<slug>\`.
2. В `%USERPROFILE%\.petdex\windows-settings.json` поставить `"active_pet": "<slug>"` (остальные ключи не удалять).
3. Перезапустить Petdex: `Stop-Process -Name petdex-windows; Start-Process "$env:LOCALAPPDATA\Petdex\petdex-windows.exe"`.
4. Или сделать то же через UI: ярлык **OpenCode Pets** → выбрать питомца в списке слева.

## Проверка

- `Get-ChildItem %USERPROFILE%\.petdex\pets` — папка на месте.
- В настройках питомец есть в списке, миниатюра не пустая.
- `GET http://127.0.0.1:7777/state` (заголовок `X-Petdex-Update-Token` из `%USERPROFILE%\.petdex\runtime\update-token`) отвечает `"ok":true`.
- Питомец появился на экране и анимируется после «Перезапустить».

## Чего не делать

- Не переименовывать PNG в `.webp` и не использовать анимированный WebP — Petdex его не примет.
- Не менять и не патчить `petdex-windows.exe`: это ломает обновления и провоцирует антивирус.
- Не использовать пробелы, заглавные буквы и не-латиницу в slug.
- Не удалять `%USERPROFILE%\.petdex\opencode-pets\config.json`: там реплики пользователя.
