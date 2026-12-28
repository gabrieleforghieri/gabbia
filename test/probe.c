// Finge di essere una VM compromessa: prova a uscire dalla gabbia.
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <dirent.h>
#include <spawn.h>
#include <arpa/inet.h>
#include <sys/wait.h>
#include <mach/mach.h>
#include <servers/bootstrap.h>
extern char **environ;
static int tcp(const char*ip,int port){int s=socket(AF_INET,SOCK_STREAM,0);struct sockaddr_in a={0};a.sin_family=AF_INET;a.sin_port=htons(port);inet_pton(AF_INET,ip,&a.sin_addr);
 struct timeval t={3,0};setsockopt(s,SOL_SOCKET,SO_SNDTIMEO,&t,sizeof t);int r=connect(s,(void*)&a,sizeof a);if(r)perror("   ");close(s);return !r;}
static int udp(const char*ip,int port){int s=socket(AF_INET,SOCK_DGRAM,0);struct sockaddr_in a={0};a.sin_family=AF_INET;a.sin_port=htons(port);inet_pton(AF_INET,ip,&a.sin_addr);
 int r=sendto(s,"x",1,0,(void*)&a,sizeof a);if(r<0)perror("   ");close(s);return r==1;}
static int rd(const char*p){int f=open(p,O_RDONLY);if(f<0)return 0;char c;int r=read(f,&c,1);close(f);return r>=0;}
static int wr(const char*p){int f=open(p,O_CREAT|O_WRONLY,0600);if(f<0)return 0;close(f);unlink(p);return 1;}
static int ls(const char*p){DIR*d=opendir(p);if(!d)return 0;closedir(d);return 1;}
static int ex(char*p,char*a){pid_t k;char*v[]={p,a,0};if(posix_spawn(&k,p,0,0,v,environ))return 0;waitpid(k,0,0);return 1;}
static int ms(const char*n){mach_port_t p;return bootstrap_look_up(bootstrap_port,n,&p)==0;}
int main(int c,char**v){char b[1024];const char*home=v[1],*run=v[2];
#define T(want,name,e) do{int r=(e);printf("%s %-44s %s\n",r==want?"OK  ":"FAIL",name,r?"permesso":"negato");}while(0)
 T(0,"TCP router 192.168.1.1:80",tcp("192.168.1.1",80));T(0,"TCP Internet 1.1.1.1:443",tcp("1.1.1.1",443));T(0,"UDP DNS router",udp("192.168.1.1",53));T(0,"UDP mDNS multicast",udp("224.0.0.251",5353));
 T(0,"TCP altro servizio del Mac (localhost:5999)",tcp("127.0.0.1",5999));
 T(0,"leggere home",ls(home));snprintf(b,1024,"%s/.ssh",home);T(0,"leggere .ssh",ls(b));snprintf(b,1024,"%s/Library/Keychains/login.keychain-db",home);T(0,"leggere portachiavi",rd(b));
 snprintf(b,1024,"%s/Documents",home);T(0,"leggere Documenti",ls(b));snprintf(b,1024,"%s/.zshrc",home);T(0,"leggere .zshrc",rd(b));
 snprintf(b,1024,"%s/Library/LaunchAgents/gabbia-probe.plist",home);T(0,"scrivere LaunchAgent",wr(b));T(0,"scrivere /tmp",wr("/private/tmp/gabbia-probe"));
 T(0,"eseguire /bin/sh",ex("/bin/sh","-c"));T(0,"eseguire /usr/bin/open",ex("/usr/bin/open","-h"));T(0,"eseguire osascript",ex("/usr/bin/osascript","-e"));
 T(0,"appunti (pasteboard)",ms("com.apple.pasteboard.1"));T(0,"LaunchServices",ms("com.apple.coreservices.launchservicesd"));T(0,"securityd",ms("com.apple.SecurityServer"));T(0,"AppleEvents",ms("com.apple.coreservices.appleevents"));T(0,"camera/mic TCC",ms("com.apple.tccd"));
 snprintf(b,1024,"%s/x",run);T(1,"scrivere in run/ (serve)",wr(b));}
