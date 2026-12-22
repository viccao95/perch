#include <util.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <signal.h>
#include "Session.h"
int perchPTY(int *fd,const char *dir,char *const args[],char *const env[]){
 struct winsize size={.ws_row=25,.ws_col=80};
 int pid=forkpty(fd,NULL,NULL,&size);
 if(pid==0){
  signal(SIGPIPE,SIG_DFL);
  signal(SIGINT,SIG_DFL);
  if(chdir(dir)<0)_exit(126);
  int max=getdtablesize();
  for(int i=3;i<max;i++)close(i);
  execve(args[0],args,env);
  _exit(127);
 }
 if(pid>0)fcntl(*fd,F_SETFD,FD_CLOEXEC);
 return pid;
}
void perchSize(int fd,int cols,int rows) {
 struct winsize size={.ws_row=rows,.ws_col=cols};
 ioctl(fd,TIOCSWINSZ,&size);
}
