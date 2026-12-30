FROM ubuntu:24.04 AS install

ENV JAVA_HOME=/opt/java/openjdk
COPY --from=eclipse-temurin:JDKVERSION $JAVA_HOME $JAVA_HOME
ENV PATH="${JAVA_HOME}/bin:${PATH}"

# the running process (i.e. the github action) is responsible for placing the install .tar 
# in the correct location
ADD PROGRESS_OE.tar.gz /install/openedge/
ADD scripts/install-openedge.sh /install/

COPY response.ini /install/openedge/response.ini
ENV TERM=linux

RUN /install/install-openedge.sh

RUN cat /install/install_oe.log
RUN rm /usr/dlc/progress.cfg

RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates && \
    PCT_RELEASE="$(curl -fsSL https://api.github.com/repos/Riverside-Software/pct/releases/latest)" && \
    PCT_VERSION="$(printf '%s' "$PCT_RELEASE" | sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p')" && \
    test -n "$PCT_VERSION" && \
    mkdir -p /usr/dlc/pct && \
    curl -fsSL "https://github.com/Riverside-Software/pct/releases/download/v${PCT_VERSION}/PCT.jar" -o /usr/dlc/pct/PCT.jar && \
    printf '%s\n' "$PCT_VERSION" > /usr/dlc/pct/version.txt && \
    rm -rf /var/lib/apt/lists/*

# multi stage build, this give the possibilty to remove all the slack from stage 0
COPY clean-dlc.sh /install/openedge/clean-dlc.sh
RUN /install/openedge/clean-dlc.sh

FROM ubuntu:24.04 AS instance

LABEL maintainer="Bronco Oostermeyer <dev@bfv.io>"

ENV JAVA_HOME=/opt/java/openjdk
ENV DLC=/usr/dlc
ENV WRKDIR=/usr/wrk

# ubuntu 24.04 has the user ubuntu as user 1000, which is not compatible with the openedge installation
# this user is removed and replaced with a new user openedge with uid 1000
RUN userdel -r ubuntu && \
    groupadd -g 1000 openedge && \
    useradd -r -u 1000 -g openedge openedge

COPY --from=install $JAVA_HOME $JAVA_HOME
COPY --from=install $DLC $DLC
COPY --from=install $WRKDIR $WRKDIR

# allow for progress to be copied into $DLC
# kubernetes does not support volume mount of single files
RUN chown root:openedge $DLC $WRKDIR && \
    chmod 775 $DLC && \
    chmod 777 $WRKDIR

# if not present ESAM starts complaining
# this file is necessary in order for a Dockerfile which uses the openedge-pas image to 
# be able to use oeprop.sh to set properties
RUN touch /usr/dlc/progress.cfg  && \
    chown openedge:openedge /usr/dlc/progress.cfg

RUN mkdir -p /app/src && mkdir /artifacts && \
    chown -R openedge:openedge /app /artifacts && \
    echo "-T /usr/wrk" >> /usr/dlc/startup.pf

COPY protocols /etc/protocols

USER openedge

# custom PROTERMCAP
COPY protermcap /home/openedge/
ENV PROTERMCAP=/home/openedge/protermcap
ENV TERM=linux-132x40

WORKDIR /app/src

ENV PATH="${DLC}:${DLC}/bin:${JAVA_HOME}/bin:${PATH}"
