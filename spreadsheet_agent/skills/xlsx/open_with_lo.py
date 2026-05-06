import subprocess
import sys
import os
import time

def main():
    if len(sys.argv) < 2:
        print("Usage: python open_with_lo.py <excel_file>")
        return
    
    excel_file = sys.argv[1]
    user_profile = f"file:///tmp/lo_profile_{os.getpid()}"
    
    # Start LibreOffice in headless mode
    cmd = [
        '/Applications/LibreOffice.app/Contents/MacOS/soffice',
        '--headless',
        '--norestore',
        '-env:UserInstallation=' + user_profile,
        excel_file
    ]
    
    proc = subprocess.Popen(cmd)
    time.sleep(5)  # Wait for LO to load
    
    # Now quit LibreOffice
    subprocess.run(['/Applications/LibreOffice.app/Contents/MacOS/soffice', '--headless', '--quit'], capture_output=True)
    time.sleep(2)
    
    # Kill any remaining processes
    subprocess.run(['pkill', '-9', 'soffice'], capture_output=True)
    print("Done")

if __name__ == '__main__':
    main()
