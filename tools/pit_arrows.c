/* Single accepted AC pit order. No hooks, mounts, network, persistent service
   or background windows. Only the four direction keys for this installation. */
#define _WIN32_WINNT 0x0601
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <wchar.h>
#include <string.h>
static wchar_t expected[2048];
static char req[64],ack[64],stop[64];
static const char *token;
static DWORD game;
static HWND focus;
static int active(void){
    HWND w=GetForegroundWindow();
    DWORD pid=0;
    if(!w||IsIconic(w)||!IsWindowVisible(w)||(focus && w!=focus))return 0;
    GetWindowThreadProcessId(w,&pid);
    if(!pid||(game && pid!=game))return 0;
    HANDLE h=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);
    if(!h)return 0;
    wchar_t file[2048]; DWORD limit=2048;
    int ok=QueryFullProcessImageNameW(h,0,file,&limit) && !_wcsicmp(file,expected);
    CloseHandle(h);
    if(ok){game=pid;focus=w;}
    return ok;
}
static int exists(const char *p){return GetFileAttributesA(p)!=INVALID_FILE_ATTRIBUTES;}
static int ack_seq(int seq){
    /* Wine denies replacing a file while a reader still has it open.
       A unique empty receipt is published atomically and never read as data. */
    char next[64];
    snprintf(next,sizeof(next),"q%s.ack%03d",token,seq);
    HANDLE f=CreateFileA(next,GENERIC_WRITE,FILE_SHARE_READ|FILE_SHARE_DELETE,NULL,
      CREATE_NEW,FILE_ATTRIBUTE_NORMAL,NULL);
    if(f==INVALID_HANDLE_VALUE)return 0;
    CloseHandle(f);
    if(*ack)DeleteFileA(ack);
    strcpy(ack,next);
    return 1;
}
static int tap(int c){
    const char *keys="LRUD";const char *p=c>0?strchr(keys,c):NULL;
    if(!p||!active()||exists(stop))return 0;
    const int exclude[]={VK_CONTROL,VK_SHIFT,VK_MENU,VK_LWIN,VK_RWIN,VK_LEFT,VK_RIGHT,VK_UP,VK_DOWN,VK_RETURN,VK_ESCAPE,VK_TAB};
    for(unsigned i=0;i<sizeof(exclude)/sizeof(*exclude);i++)if(GetAsyncKeyState(exclude[i])&0x8000)return 0;
    const WORD code[]={VK_LEFT,VK_RIGHT,VK_UP,VK_DOWN};
    INPUT k;ZeroMemory(&k,sizeof k);k.type=INPUT_KEYBOARD;
    k.ki.wVk=code[p-keys];
    k.ki.wScan=(WORD)MapVirtualKeyW(k.ki.wVk,MAPVK_VK_TO_VSC);
    k.ki.dwFlags=KEYEVENTF_EXTENDEDKEY;
    if(GetForegroundWindow()!=focus||SendInput(1,&k,sizeof(k))!=1)return 0;
    Sleep(55);
    k.ki.dwFlags|=KEYEVENTF_KEYUP;
    if(SendInput(1,&k,sizeof(k))!=1) { Sleep(5);SendInput(1,&k,sizeof(k));return 0; }
    return active();
}
static int relay(void){
    if(!active()||exists(req)||exists(stop)||!ack_seq(0))return 12;
    int last=0;
    DWORD start=GetTickCount(),since=start;
    while(GetTickCount()-start<26000 && GetTickCount()-since<2800){
        if(exists(stop))return 0;
        if(GetForegroundWindow()!=focus)return 13;
        if(!exists(req)){Sleep(9);continue;}
        WIN32_FILE_ATTRIBUTE_DATA attr;
        if(!GetFileAttributesExA(req,GetFileExInfoStandard,&attr))continue;
        FILE *f=fopen(req,"rb");if(!f){Sleep(6);continue;}
        char buf[11]={0};
        size_t n=fread(buf,1,sizeof(buf)-1,f);fclose(f);
        if(n!=4||buf[0]<'0'||buf[0]>'9'||buf[1]<'0'||buf[1]>'9'||buf[2]<'0'||buf[2]>'9')return 14;
        int k=(buf[0]-48)*100+(buf[1]-48)*10+buf[2]-48;
        if(k!=last+1||k>180)return 15;
        FILETIME tm;GetSystemTimeAsFileTime(&tm);
        ULARGE_INTEGER now,stamp;
        now.HighPart=tm.dwHighDateTime;now.LowPart=tm.dwLowDateTime;
        stamp.HighPart=attr.ftLastWriteTime.dwHighDateTime;stamp.LowPart=attr.ftLastWriteTime.dwLowDateTime;
        if(now.QuadPart>stamp.QuadPart+4000000ULL || stamp.QuadPart>now.QuadPart+1000000ULL)return 16;
        if(!DeleteFileA(req)||!tap(buf[3]))return 17;
        if(!ack_seq(k))return 18;
        last=k;since=GetTickCount();
    }
    return 19;
}
int main(int argc,char **argv){
    if(argc!=2||strlen(argv[1])!=16||strspn(argv[1],"0123456789")!=16)return 2;
    const wchar_t *suffix=L"\\apps\\lua\\CorsaHUD\\CHPit.exe";
    DWORD len=GetModuleFileNameW(NULL,expected,2048);
    if(len>=2048||len<=wcslen(suffix)||_wcsicmp(expected+len-wcslen(suffix),suffix))return 3;
    wcscpy(expected+len-wcslen(suffix),L"\\acs.exe");
    wchar_t cwd[2048];len=GetCurrentDirectoryW(2048,cwd);
    const wchar_t *dir=L"\\Assetto Corsa\\CorsaHUD\\pit";
    if(len>=2048||len<=wcslen(dir)||_wcsicmp(cwd+len-wcslen(dir),dir))return 4;
    snprintf(req,sizeof(req),"q%s.cmd1",argv[1]);
    token=argv[1];
    snprintf(stop,sizeof(stop),"q%s.stop",argv[1]);
    int r=relay();
    DeleteFileA(req);DeleteFileA(stop);if(*ack)DeleteFileA(ack);
    return r;
}
