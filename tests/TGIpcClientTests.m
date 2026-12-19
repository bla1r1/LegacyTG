//
// TGIpcClientTests.m - Standalone Foundation host test for TGIpcClient against tg-bgd.
//
#import <Foundation/Foundation.h>
#import "TGIpcClient.h"
#import "TGIpcProtocol.h"

#include <assert.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

int main(int argc, char **argv) {
	@autoreleasepool {
		assert(argc > 1 && argv[1][0]);
		const char *daemon_bin = argv[1];

		char sock_path[] = "/tmp/tg-bgd-client-XXXXXX.sock";
		int tmp = mkstemps(sock_path, 5);
		assert(tmp >= 0);
		close(tmp);
		unlink(sock_path);

		pid_t pid = fork();
		assert(pid >= 0);
		if (pid == 0) {
			execl(daemon_bin, daemon_bin, "--socket", sock_path, (char *)NULL);
			_exit(127);
		}

		NSString *path = [NSString stringWithUTF8String:sock_path];
		TGIpcClient *client = [[TGIpcClient alloc] init];
		NSError *err = nil;
		BOOL connected = NO;
		for (int i = 0; i < 50; i++) {
			err = nil;
			if ([client connectToPath:path error:&err]) {
				connected = YES;
				break;
			}
			usleep(20000);
		}
		assert(connected);
		assert(client.state == TGIpcClientStateReady);
		assert(client.connected);
		assert(client.daemonRunning);

		NSData *ping = [@"client-ping" dataUsingEncoding:NSUTF8StringEncoding];
		NSData *pong = [client pingWithPayload:ping error:&err];
		assert(pong != nil && [pong isEqualToData:ping]);

		NSDictionary *req = @{ @"@type" : @"getOption", @"name" : @"version" };
		assert([client setClientModeForeground:YES error:&err]);
		assert([client sendJson:req requestId:7 error:&err]);

		NSDictionary *reply = [client executeJson:req requestId:42 error:&err];
		assert(reply != nil);
		assert([reply[@"@type"] isEqualToString:@"error"]);
		assert([reply[@"code"] integerValue] == 501);

		assert(tg_ipc_send_frame(client.fileDescriptor, TGIpcMsgShutdown, 0, NULL, 0) == 0);
		[client close];
		assert(!client.connected);

		int status = 0;
		assert(waitpid(pid, &status, 0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0);
		printf("[PASS] TGIpcClient end-to-end against tg-bgd\n");
	}
	return 0;
}
