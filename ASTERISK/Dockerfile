FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && \
    apt-get install -y asterisk && \
    rm -rf /var/lib/apt/lists/*

EXPOSE 5060/udp 5060/tcp 10000-10020/udp

CMD ["asterisk", "-f", "-vvv"]