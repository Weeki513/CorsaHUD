"""Original nonmusical radio attention cue, deterministic 48 kHz PCM."""
import math,random,struct,wave
from pathlib import Path

RATE=48000

def pulse(duration,seed):
    # Speech-band radio open. A short filtered noise burst frames a steady
    # carrier and a quiet harmonic. Both speakers get the same clear centre.
    rng=random.Random(seed)
    count=round(duration*RATE)
    tau=math.tau
    hi=lo=0.
    out=[]
    for i in range(count):
        t=i/RATE
        x=rng.uniform(-1.,1.)
        hi+=.38*(x-hi)
        lo+=.12*(x-lo)
        ramp=min(1.,t/.002,(count-1-i)/(.009*RATE))
        gate=min(1.,max(0.,(t-.012)/.004),max(0.,(duration-.016-t)/.013))
        noise=(hi-lo)*(.058+.95*math.exp(-t/.009)+.45*math.exp(-((t-duration+.013)/.006)**2))
        phase=tau*(1660*t+1.15*(1-math.exp(-t/.005)))
        tone=(math.sin(phase)+.124*math.sin(2*phase+.8))*.82
        out.append(ramp*(gate*tone+noise))
    return out

def generate(target):
    short=pulse(.153,706)
    for filename,signal in ((target,short),(target.with_name('ch-radio.wav'),short+[0]*round(RATE*.084)+pulse(.178,214))):
        gain=round(32767*.878)/max(map(abs,signal))
        buf=struct.pack('<%dh'%len(signal),*(round(x*gain) for x in signal))
        with wave.open(str(filename),'wb') as wav:
            wav.setparams((1,2,RATE,0,'NONE','not compressed'))
            wav.writeframes(buf)

if __name__=='__main__':
    generate(Path(__file__).resolve().parents[1]/'src/CorsaHUD/ch-alert.wav')
