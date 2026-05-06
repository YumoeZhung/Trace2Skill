import subprocess
import json
import sys

def recalc(excel_file, timeout=30):
    # Launch LibreOffice in headless mode and let it open/save
    cmd = [
        '/Applications/LibreOffice.app/Contents/MacOS/soffice',
        '--headless',
        '--calc',
        '--norestore',
        '-env:UserInstallation=file:///tmp/lo_user_profile',
        excel_file
    ]
    
    try:
        result = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        print(json.dumps({"status": "success", "stderr": result.stderr}))
    except subprocess.TimeoutExpired:
        print(json.dumps({"status": "timeout"}))
    finally:
        # Kill any remaining processes
        subprocess.run(['pkill', '-9', 'soffice'], capture_output=True)

if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(json.dumps({"error": "No file specified"}))
        sys.exit(1)
    recalc(sys.argv[1])
