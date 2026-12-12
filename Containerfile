ARG FEDORA_MAJOR_VERSION=45
ARG SILVERBLUE_IMAGE_SOURCE=quay.io/fedora/fedora-silverblue
ARG SILVERBLUE_POINT_RELEASE=""

FROM ${SILVERBLUE_IMAGE_SOURCE}:${FEDORA_MAJOR_VERSION}${SILVERBLUE_POINT_RELEASE} AS silverblue

RUN kernel_package=$(rpm -q kernel) && \
    kernel_version=${kernel_package#kernel-} && \
    kernel_ver=${kernel_version%%-*} && \
    kernel_rel_arch=${kernel_version#*-} && \
    kernel_rel=${kernel_rel_arch%.*} && \
    kernel_arch=${kernel_rel_arch##*.} && \
    echo KERNEL_PACKAGE="$kernel_package" >> /tmp/environment && \
    echo KERNEL_VERSION="$kernel_version" >> /tmp/environment && \
    echo KERNEL_VER="$kernel_ver" >> /tmp/environment && \
    echo KERNEL_REL="$kernel_rel" >> /tmp/environment && \
    echo KERNEL_ARCH="$kernel_arch" >> /tmp/environment && \
    cat /etc/os-release >> /tmp/environment

RUN cat /tmp/environment

FROM quay.io/fedora/fedora:${FEDORA_MAJOR_VERSION} AS builds

ENV BUILD_DIR=/build
ENV SCRIPTS_DIR=${BUILD_DIR}/scripts
ENV PACKAGES_DIR=${BUILD_DIR}/packages
ENV REPOS_DIR=${BUILD_DIR}/repos
ENV KEYS_DIR=${BUILD_DIR}/keys
ENV POLICIES_DIR=${BUILD_DIR}/policies
ENV KMODS_RPM_DIR=${BUILD_DIR}/akmods-rpms
ENV ENV_FILE=${BUILD_DIR}/environment
ENV RPM_BUILD_DIR=${BUILD_DIR}/rpm-builds
ENV LOCAL_RPM_DIR=${RPM_BUILD_DIR}/rpms
ENV PATH=${PATH}:${SCRIPTS_DIR}

COPY --from=silverblue /tmp/environment ${ENV_FILE}
COPY ./scripts/deps/common $SCRIPTS_DIR/deps/common
RUN source ./$SCRIPTS_DIR/deps/common/env.sh

# Akmods
RUN dnf -y install fedora-repos-archive
# Not all kernel versions of Silverblue make it to the archive so install the kernel from koji
RUN source $ENV_FILE && dnf -y --enablerepo=updates-archive --setopt=install_weak_deps=False install \
    "https://kojipkgs.fedoraproject.org/packages/kernel/${KERNEL_VER}/${KERNEL_REL}/${KERNEL_ARCH}/kernel-core-${KERNEL_VER}-${KERNEL_REL}.${KERNEL_ARCH}.rpm" \
    "https://kojipkgs.fedoraproject.org/packages/kernel/${KERNEL_VER}/${KERNEL_REL}/${KERNEL_ARCH}/kernel-modules-core-${KERNEL_VER}-${KERNEL_REL}.${KERNEL_ARCH}.rpm" \
    "https://kojipkgs.fedoraproject.org/packages/kernel/${KERNEL_VER}/${KERNEL_REL}/${KERNEL_ARCH}/kernel-devel-${KERNEL_VER}-${KERNEL_REL}.${KERNEL_ARCH}.rpm"

COPY ./scripts/deps/repo.sh $SCRIPTS_DIR/deps/repo.sh
COPY ./scripts/build-akmods $SCRIPTS_DIR/build-akmods
COPY ./repos $REPOS_DIR
COPY ./keys $KEYS_DIR
COPY ./packages $PACKAGES_DIR
RUN source $ENV_FILE && build-akmods $KERNEL_VERSION $KMODS_RPM_DIR

# RPM specs
RUN dnf install -y rpmdevtools rpmlint systemd-rpm-macros glib2 gettext
COPY ./scripts/build-rpms $SCRIPTS_DIR

COPY ./spec-files $RPM_BUILD_DIR/spec-files
RUN build-rpms $RPM_BUILD_DIR/spec-files

FROM silverblue

ENV BUILD_DIR=/build
ENV SCRIPTS_DIR=${BUILD_DIR}/scripts
ENV PACKAGES_DIR=${BUILD_DIR}/packages
ENV REPOS_DIR=${BUILD_DIR}/repos
ENV KEYS_DIR=${BUILD_DIR}/keys
ENV POLICIES_DIR=${BUILD_DIR}/policies
ENV KMODS_RPM_DIR=${BUILD_DIR}/akmods-rpms
ENV RPM_BUILD_DIR=${BUILD_DIR}/rpm-builds
ENV LOCAL_RPM_DIR=${RPM_BUILD_DIR}/rpms
ENV PATH=${PATH}:${SCRIPTS_DIR}

COPY --from=builds ${KEYS_DIR} ${KEYS_DIR}
COPY ./scripts/deps/common $SCRIPTS_DIR/deps/common
RUN source ./$SCRIPTS_DIR/deps/common/env.sh

COPY --from=builds $LOCAL_RPM_DIR $LOCAL_RPM_DIR
COPY --from=builds $KMODS_RPM_DIR $KMODS_RPM_DIR

COPY ./scripts/deps $SCRIPTS_DIR/deps
COPY ./scripts/install-packages $SCRIPTS_DIR/install-packages
COPY ./repos $REPOS_DIR
COPY ./keys $KEYS_DIR

RUN --mount=type=cache,dst=/var/cache \
    rm -rf /var/cache/*

COPY ./packages/nvidia.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages nvidia.yml

COPY ./packages/multimedia.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages multimedia.yml

COPY ./packages/gaming.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages gaming.yml

COPY ./packages/containers.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages containers.yml

COPY ./packages/development.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages development.yml

COPY ./packages/gnome.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages gnome.yml

COPY ./packages/tools.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages tools.yml

COPY ./packages/utilities.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages utilities.yml

COPY ./packages/vm.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages vm.yml

COPY ./packages/redtide.yml ${PACKAGES_DIR}/
RUN --mount=type=cache,dst=/var/cache \
    install-packages redtide.yml

RUN source $SCRIPTS_DIR/deps/common/bash-color.sh && \
    rm -rf $BUILD_DIR && \
    echo_color "Committing changes to container" && \
    ostree container commit && \
    echo_success "Successfully built image"
