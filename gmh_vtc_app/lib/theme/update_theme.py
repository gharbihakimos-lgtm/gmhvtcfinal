import re

with open('c:\\gmh_vtc_app\\gmh_vtc_app\\lib\\theme\\app_theme.dart', 'r', encoding='utf-8') as f:
    content = f.read()

# Replace withOpacity with withValues(alpha: ...)
content = re.sub(r'\.withOpacity\((.*?)\)', r'.withValues(alpha: \1)', content)

with open('c:\\gmh_vtc_app\\gmh_vtc_app\\lib\\theme\\app_theme.dart', 'w', encoding='utf-8') as f:
    f.write(content)

print("Updated app_theme.dart")
