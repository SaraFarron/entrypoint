# Outbound mail for the apps. Postfix delivers to each recipient's mail server, and opendkim signs the messages.
FROM debian:trixie-slim
ENV DEBIAN_FRONTEND=noninteractive
RUN echo "postfix postfix/main_mailer_type select Internet Site" | debconf-set-selections \
 && apt-get update \
 && apt-get install -y --no-install-recommends postfix opendkim opendkim-tools openssl \
 && rm -rf /var/lib/apt/lists/*
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
EXPOSE 25
ENTRYPOINT ["/entrypoint.sh"]
