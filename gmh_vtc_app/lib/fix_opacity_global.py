import os
import re

lib_dir = 'c:\\gmh_vtc_app\\gmh_vtc_app\\lib'

for root, dirs, files in os.walk(lib_dir):
    for file in files:
        if file.endswith('.dart'):
            filepath = os.path.join(root, file)
            with open(filepath, 'r', encoding='utf-8') as f:
                content = f.read()
            
            if '.withOpacity(' in content:
                content = re.sub(r'\.withOpacity\((.*?)\)', r'.withValues(alpha: \1)', content)
                with open(filepath, 'w', encoding='utf-8') as f:
                    f.write(content)
                print(f"Updated {file}")

print("Opacity fixed across lib directory!")
