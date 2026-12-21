ARG BASE_IMAGE=ghcr.io/robotastic/trunk-recorder:edge@sha256:d0299591441159e4c3844668975821a76aa7295340c0bb3b10d0945d67240bb7

# SDRplay no longer serves the 3.07 installers. Reuse only the unmodified
# vendor payload and its redistribution license from our published release.
FROM ghcr.io/usa-reddragon/trunk-recorder-soapysdrplay3-prometheus:v4.7.1@sha256:2ea0ecd2cdb09a411b2473fc0465db5ebc12574c7df44eb3288a0ea6aded0e38 AS sdrplay-sdk

FROM ${BASE_IMAGE}

ARG TARGETARCH

# The upstream runtime images bundle these for container builds, not recording.
RUN apt-get purge -y docker.io containerd runc

COPY --from=sdrplay-sdk /usr/share/licenses/libsdrplay/LICENSE /usr/share/licenses/libsdrplay/LICENSE
COPY --from=sdrplay-sdk /etc/udev/rules.d/66-mirics.rules /etc/udev/rules.d/66-mirics.rules
COPY --from=sdrplay-sdk /usr/bin/sdrplay_apiService /usr/bin/sdrplay_apiService
COPY --from=sdrplay-sdk /usr/include/sdrplay_api*.h /usr/include/
COPY --from=sdrplay-sdk /usr/lib/libsdrplay_api.so.3.07 /usr/lib/
RUN ln -s libsdrplay_api.so.3.07 /usr/lib/libsdrplay_api.so.2 && \
    ln -s libsdrplay_api.so.3.07 /usr/lib/libsdrplay_api.so

# renovate: datasource=github-tags depName=pothosware/SoapySDRPlay3
ARG SOAPYSDRPLAY3_VERSION=soapy-sdrplay3-0.4.2
RUN export DEBIAN_FRONTEND=noninteractive && \
    apt-get update && \
    apt-get install --no-install-recommends --no-install-suggests -y \
      git \
      cmake \
      libsoapysdr-dev \
      build-essential && \
    git clone https://github.com/pothosware/SoapySDRPlay3.git -b ${SOAPYSDRPLAY3_VERSION} /tmp/SoapySDRPlay3 && \
    OLDPWD=$(pwd) && \
    cd /tmp/SoapySDRPlay3 && \
    mkdir build && \
    cd build && \
    cmake -DCMAKE_INSTALL_PREFIX=/usr .. && \
    make -j$(nproc) && \
    make install && \
    ldconfig && \
    cd "${OLDPWD}" && \
    rm -rf /tmp/SoapySDRPlay3 && \
    apt-get remove -y libsoapysdr-dev cmake git build-essential && \
    rm -rf /var/lib/apt/lists/*

# renovate: datasource=github-releases depName=just-containers/s6-overlay
ARG S6_OVERLAY_VERSION=v3.1.6.0
ADD https://github.com/just-containers/s6-overlay/releases/download/${S6_OVERLAY_VERSION}/s6-overlay-noarch.tar.xz /tmp
RUN tar -C / -Jxpf /tmp/s6-overlay-noarch.tar.xz
RUN \
    case ${TARGETARCH} in \
        amd64) \
            filename="s6-overlay-x86_64.tar.xz" \
            ;; \
        arm64) \
            filename="s6-overlay-aarch64.tar.xz" \
            ;; \
        arm) \
            filename="s6-overlay-arm.tar.xz" \
            ;; \
        *) \
            echo "Unknown target arch: ${TARGETARCH}" \
            exit 1 \
            ;; \
    esac && \
    curl -fSsL https://github.com/just-containers/s6-overlay/releases/download/${S6_OVERLAY_VERSION}/${filename} -o /tmp/${filename} && \
    tar -C / -Jxpf /tmp/${filename} && \
    rm -rf /tmp/${filename}

RUN <<__DOCKER__EOF__
mkdir -p /etc/s6-overlay/s6-rc.d/sdrplay_apiService/dependencies.d /etc/s6-overlay/s6-rc.d/trunk-recorder/dependencies.d

echo longrun > /etc/s6-overlay/s6-rc.d/sdrplay_apiService/type
echo longrun > /etc/s6-overlay/s6-rc.d/trunk-recorder/type

touch /etc/s6-overlay/s6-rc.d/user/contents.d/sdrplay_apiService
touch /etc/s6-overlay/s6-rc.d/user/contents.d/trunk-recorder
touch /etc/s6-overlay/s6-rc.d/sdrplay_apiService/dependencies.d/base
touch /etc/s6-overlay/s6-rc.d/trunk-recorder/dependencies.d/sdrplay_apiService

cat <<__EOF__ > /etc/s6-overlay/s6-rc.d/sdrplay_apiService/run
#!/command/execlineb -P
/usr/bin/sdrplay_apiService
__EOF__

cat <<__EOF__ > /etc/s6-overlay/s6-rc.d/trunk-recorder/run
#!/command/execlineb -P
trunk-recorder --config=/app/config.json
__EOF__

echo -n 5 > /etc/s6-overlay/s6-rc.d/sdrplay_apiService/max-death-tally
echo -n 5 > /etc/s6-overlay/s6-rc.d/trunk-recorder/max-death-tally

chmod +x /etc/s6-overlay/s6-rc.d/*/run
__DOCKER__EOF__

ENV S6_CMD_RECEIVE_SIGNALS=1

ENTRYPOINT ["/init"]
