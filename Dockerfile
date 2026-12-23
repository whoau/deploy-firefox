FROM jlesage/firefox:v26.12.2

# Alpine-based image: use apk (add-pkg is the baseimage helper)
RUN add-pkg python3 py3-boto3 openssl tar

COPY profile-sync.sh /usr/local/bin/profile-sync.sh
COPY rootfs/ /
RUN chmod +x /usr/local/bin/profile-sync.sh \
             /etc/cont-init.d/54-profile-restore.sh \
             /etc/cont-finish.d/50-profile-backup.sh

ENV PROFILE_DIR=/config

RUN rm -f /etc/cont-init.d/08-clear-tmp-dir.sh
