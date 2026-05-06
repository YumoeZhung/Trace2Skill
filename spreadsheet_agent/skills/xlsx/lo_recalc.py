import subprocess
import sys
import os

def main():
    if len(sys.argv) < 2:
        print("Usage: python lo_recalc.py <excel_file>")
        return
    
    excel_file = sys.argv[1]
    user_profile = f"file:///tmp/lo_profile_{os.getpid()}"
    
    # Start LibreOffice in headless mode with calculation enabled
    cmd = [
        '/Applications/LibreOffice.app/Contents/MacOS/soffice',
        '--headless',
        '--invisible',
        '--norestore',
        f'-env:UserInstallation={user_profile}',
        'macro:///Standard.Module1.RecalculateAndSave',
        excel_file
    ]
    
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    print(f"stdout: {result.stdout}")
    print(f"stderr: {result.stderr}")
    print(f"returncode: {result.returncode}")

if __name__ == '__main__':
    main()
