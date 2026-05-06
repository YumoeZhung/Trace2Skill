import subprocess
import time
import os
import sys

def main():
    excel_file = sys.argv[1]
    user_profile = f"/tmp/lo_calc_{os.getpid()}"
    
    # Clean any existing lock files
    for d in [f'/tmp/lo_calc_*']:
        import glob
        for p in glob.glob(d):
            import shutil
            shutil.rmtree(p, ignore_errors=True)
    
    os.makedirs(user_profile, exist_ok=True)
    
    cmd = [
        '/Applications/LibreOffice.app/Contents/MacOS/soffice',
        '--headless',
        '--norestore',
        '-env:UserInstallation=' + user_profile,
        '--nodefault',
        'macro:///Standard.Module1.RecalcAll'
    ]
    
    # First check if LO macro exists, else just open and close
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
    print(f"Return code: {result.returncode}")
    
    subprocess.run(['pkill', '-9', 'soffice'], capture_output=True)
    time.sleep(1)

if __name__ == '__main__':
    main()
