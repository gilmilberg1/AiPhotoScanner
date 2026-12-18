# מסירה לסוכן אחר

ה־commit למסירה הוא `94acb380fe68dfce84db880fece54abb744697fc` בענף `photos`.

לשחזור מריפו bundle:

```bash
git clone -b photos PhotoSearch-0.1.1.bundle PhotoSearch
cd PhotoSearch
```

ה־APK שנבדק נמצא ליד קובץ ה־bundle בארכיון המסירה. מודלי `text.onnx` ו־`vision.onnx` אינם נשמרים ב־Git בגלל גודלם. `models.sh` מוריד את גרסאותיהם הנעולות ובודק SHA-256. אין לבצע `git push` בלי לבחור יעד והרשאה מפורשים.
