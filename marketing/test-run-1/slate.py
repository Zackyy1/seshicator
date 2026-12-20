import subprocess, sys
raw = subprocess.run(["ffmpeg","-v","error","-i",sys.argv[1],"-vf","crop=8:8:20:1880,scale=1:1,format=rgb24","-f","rawvideo","-"],capture_output=True).stdout
for i in range(0,len(raw),3):
    r,g,b = raw[i],raw[i+1],raw[i+2]
    if not (r>200 and g<60 and b>200):
        print(f"{(i//3)/60:.3f}"); break
