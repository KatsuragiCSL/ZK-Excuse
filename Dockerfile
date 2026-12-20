FROM ubuntu:24.04

RUN apt-get update && apt-get install -y curl git ca-certificates && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
 && apt-get install -y nodejs

ENV PATH="/root/.nargo/bin:/root/.bb:${PATH}"

# Install Noir (nargo) & Barretenberg (bb)
RUN curl -L https://raw.githubusercontent.com/noir-lang/noirup/refs/heads/main/install | bash \
 && noirup \
 && curl -L https://raw.githubusercontent.com/AztecProtocol/aztec-packages/refs/heads/next/barretenberg/bbup/install | bash \
 && bbup

WORKDIR /work