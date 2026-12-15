# Reproducible legacy AOSP 1.6 (Donut / android-1.6_r2) builder.
# Uses 100% open-source packages from official Ubuntu 14.04 archives
# (GCC 4.4, OpenJDK 6 with -source 1.5 -target 1.5, GNU Make 3.81, Flex 2.5.35).
FROM ubuntu:14.04

ENV DEBIAN_FRONTEND=noninteractive

RUN dpkg --add-architecture i386 && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        gnupg \
        flex \
        bison \
        gperf \
        build-essential \
        gcc-4.4 \
        g++-4.4 \
        gcc-4.4-multilib \
        g++-4.4-multilib \
        zip \
        unzip \
        zlib1g-dev \
        zlib1g-dev:i386 \
        libc6-dev-i386 \
        lib32ncurses5-dev \
        lib32z1-dev \
        lib32readline-gplv2-dev \
        x11proto-core-dev \
        libx11-dev:i386 \
        libgl1-mesa-dev:i386 \
        libxml2-utils \
        xsltproc \
        python2.7 \
        python \
        openjdk-6-jdk \
        make \
        patch \
        file \
        bc \
        cpio \
        rsync \
        lzop \
        libswitch-perl \
    && rm -rf /var/lib/apt/lists/*

# Pin GCC 4.4 / G++ 4.4 as the default host compiler for AOSP 1.6
RUN update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-4.4 100 && \
    update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-4.4 100 && \
    ln -sf /usr/lib/i386-linux-gnu/mesa/libGL.so.1 /usr/lib/i386-linux-gnu/libGL.so || true

ENV JAVA_HOME=/usr/lib/jvm/java-6-openjdk-amd64
ENV PATH="${JAVA_HOME}/bin:${PATH}"

WORKDIR /aosp
