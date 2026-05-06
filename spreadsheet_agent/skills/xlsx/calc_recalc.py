import subprocess
import sys
import os
import time
import tempfile

def main():
    if len(sys.argv) < 2:
        print("Usage: python calc_recalc.py <excel_file>")
        return
    
    excel_file = sys.argv[1]
    user_profile = f"/tmp/lo_profile_{os.getpid()}"
    os.makedirs(user_profile, exist_ok=True)
    
    # Start LibreOffice in headless mode and wait for it to fully load
    cmd = [
        '/Applications/LibreOffice.app/Contents/MacOS/soffice',
        '--headless',
        '--norestore',
        '-env:UserInstallation=' + user_profile,
        '--nodefault',
        excel_file
    ]
    
    proc = subprocess.Popen(cmd)
    time.sleep(8)  # Wait longer for LO to fully initialize
    
    # Send quit command via unoconv or just kill
    subprocess.run([
        '/Applications/LibreOffice.app/Contents/MacOS/soffice',
        '--headless', '--quit'
    ], capture_output=True)
    
    time.sleep(2)
    subprocess.run(['pkill', '-9', 'soffice'], capture_output=True)
    
    print("LibreOffice processing complete")

if __name__ == '__main__':
    main()
