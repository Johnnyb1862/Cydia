//
//  cydia-helper.c
//  Cydia
//
//  Root daemon installed alongside Cydia's .deb. The app leaves plain text
//  requests in /var/mobile/Library/Cydia/requests; the daemon runs dpkg for
//  each one and writes /var/mobile/Library/Cydia/results/<id>.log.
//

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#define MAX_ITEMS 64
#define MAX_PACKAGE 256
#define MAX_LINE 1200

static const char *root_prefix(void) {
    struct stat info;
    if (stat("/var/jb", &info) == 0 && S_ISDIR(info.st_mode)) {
        return "/var/jb";
    }
    return "";
}

static int ensure_directory(const char *path) {
    struct stat info;
    if (stat(path, &info) == 0) {
        if (!S_ISDIR(info.st_mode)) {
            return -1;
        }
        chmod(path, 0777);
        return 0;
    }
    if (mkdir(path, 0777) != 0 && errno != EEXIST) {
        return -1;
    }
    chmod(path, 0777);
    return 0;
}

static void trim_newline(char *text) {
    size_t length = strlen(text);
    while (length > 0 && (text[length - 1] == '\n' || text[length - 1] == '\r')) {
        text[--length] = '\0';
    }
}

static void read_request(const char *path,
                         char *operation, size_t operation_length,
                         char files[MAX_ITEMS][MAX_LINE], int *file_count,
                         char packages[MAX_ITEMS][MAX_PACKAGE], int *package_count,
                         char *request_id, size_t id_length) {
    *file_count = 0;
    *package_count = 0;
    operation[0] = '\0';
    request_id[0] = '\0';

    FILE *file = fopen(path, "r");
    if (file == NULL) {
        return;
    }

    char line[MAX_LINE];
    while (fgets(line, sizeof(line), file) != NULL) {
        trim_newline(line);
        if (strncmp(line, "operation=", 10) == 0) {
            snprintf(operation, operation_length, "%s", line + 10);
        } else if (strncmp(line, "file=", 5) == 0) {
            if (*file_count < MAX_ITEMS) {
                snprintf(files[*file_count], MAX_LINE, "%s", line + 5);
                (*file_count)++;
            }
        } else if (strncmp(line, "package=", 8) == 0) {
            if (*package_count < MAX_ITEMS) {
                snprintf(packages[*package_count], MAX_PACKAGE, "%s", line + 8);
                (*package_count)++;
            }
        } else if (strncmp(line, "id=", 3) == 0) {
            snprintf(request_id, id_length, "%s", line + 3);
        }
    }

    fclose(file);
}

static int run_dpkg(const char *dpkg, int installing,
                    char files[MAX_ITEMS][MAX_LINE], int file_count,
                    char packages[MAX_ITEMS][MAX_PACKAGE], int package_count,
                    const char *log_path) {
    pid_t pid = fork();
    if (pid < 0) {
        return -1;
    }

    if (pid == 0) {
        int descriptor = open(log_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (descriptor >= 0) {
            dup2(descriptor, STDOUT_FILENO);
            dup2(descriptor, STDERR_FILENO);
            close(descriptor);
        }

        setenv("PATH", "/var/jb/usr/bin:/var/jb/usr/sbin:/usr/bin:/usr/sbin:/bin:/sbin", 1);
        setenv("HOME", "/var/root", 1);
        setenv("DEBIAN_FRONTEND", "noninteractive", 1);

        char *arguments[2 * MAX_ITEMS + 8];
        int index = 0;
        arguments[index++] = (char *)dpkg;
        if (installing) {
            arguments[index++] = "-i";
            arguments[index++] = "--force-confold";
            for (int item = 0; item < file_count; item++) {
                arguments[index++] = files[item];
            }
        } else {
            arguments[index++] = "--remove";
            for (int item = 0; item < package_count; item++) {
                arguments[index++] = packages[item];
            }
        }
        arguments[index] = NULL;

        execv(dpkg, arguments);
        fprintf(stderr, "Could not run %s: %s\n", dpkg, strerror(errno));
        _exit(127);
    }

    int status = 0;
    waitpid(pid, &status, 0);
    if (WIFEXITED(status)) {
        return WEXITSTATUS(status);
    }
    return -1;
}

int main(int argc, char *argv[]) {
    (void)argc;
    (void)argv;

    const char *prefix = root_prefix();
    char base[MAX_LINE];
    char requests[MAX_LINE];
    char results[MAX_LINE];
    char dpkg[MAX_LINE];

    snprintf(base, sizeof(base), "%s/var/mobile/Library/Cydia", prefix);
    snprintf(requests, sizeof(requests), "%s/requests", base);
    snprintf(results, sizeof(results), "%s/results", base);
    snprintf(dpkg, sizeof(dpkg), "%s/usr/bin/dpkg", prefix);

    ensure_directory(base);
    ensure_directory(requests);
    ensure_directory(results);

    for (;;) {
        DIR *directory = opendir(requests);
        if (directory != NULL) {
            struct dirent *entry = NULL;
            while ((entry = readdir(directory)) != NULL) {
                if (entry->d_name[0] == '.') {
                    continue;
                }
                size_t length = strlen(entry->d_name);
                if (length < 4 || strcmp(entry->d_name + length - 4, ".txt") != 0) {
                    continue;
                }

                char request_path[MAX_LINE];
                snprintf(request_path, sizeof(request_path), "%s/%s", requests, entry->d_name);

                char operation[32];
                char files[MAX_ITEMS][MAX_LINE];
                char packages[MAX_ITEMS][MAX_PACKAGE];
                char request_id[128];
                int file_count = 0;
                int package_count = 0;

                read_request(request_path, operation, sizeof(operation),
                             files, &file_count, packages, &package_count,
                             request_id, sizeof(request_id));

                if (request_id[0] != '\0') {
                    char log_path[MAX_LINE];
                    snprintf(log_path, sizeof(log_path), "%s/%s.log", results, request_id);

                    int status = 128;
                    if (strcmp(operation, "install") == 0) {
                        status = file_count == 0 ? 2 : run_dpkg(dpkg, 1, files, file_count, packages, package_count, log_path);
                    } else if (strcmp(operation, "remove") == 0) {
                        status = package_count == 0 ? 2 : run_dpkg(dpkg, 0, files, file_count, packages, package_count, log_path);
                    }

                    FILE *log = fopen(log_path, "a");
                    if (log != NULL) {
                        fprintf(log, "\nstatus=%d\n", status);
                        fclose(log);
                    }
                    chown(log_path, 501, 501);
                    chmod(log_path, 0644);
                }

                unlink(request_path);
            }
            closedir(directory);
        }

        sleep(1);
    }

    return 0;
}
