# infra-pitfalls-repro

インフラの構築や運用で実際に起きた問題を、手元で起こし直して直すサンプルである。AWS 側の問題も Kubernetes 側の問題も、手元で動かす AWS のエミュレーター [Floci](https://github.com/floci-io/floci) の上で起こす。

## Features

- 1 つの問題を 1 つのケースにまとめた
  - `broken/` に問題が起きる構成を、`fixed/` に解決した構成を置く
- `make verify` でケースを確かめられる
  - `broken/` では決まったエラーや状態になること、`fixed/` では直ることを見る
- 実物の AWS と手元のほかのクラスターには接続しない
  - AWS CLI、Terraform、kubectl、Helm の向け先を Floci とそのクラスターに固定している

## Requirements

- Docker
  - Floci は Docker のソケットを使い、EKS のクラスターごとに k3s のコンテナを起動する
- [mise](https://mise.jdx.dev/)
  - Terraform、AWS CLI、kubectl、Helm のバージョンをそろえ、環境変数を設定する
- make、bash、curl

## Quick Start

command:

```bash
git clone https://github.com/3-shake/infra-pitfalls-repro.git
cd infra-pitfalls-repro
mise trust
mise install

make up
make verify CASE=01-interrupted-apply
make down
```

## Cases

どこで起きた問題かは各ケースの README に書いた。

- [01-interrupted-apply](cases/01-interrupted-apply/)
  - `apply` を途中で強制終了するとロックが残り、作ったリソースが state に残らない
- [02-pod-identity-duplicate](cases/02-pod-identity-duplicate/)
  - 同じ ServiceAccount に、別のロールを指す Pod Identity の関連付けを作れない
- [03-gp2-not-default](cases/03-gp2-not-default/)
  - 既定の StorageClass が無く、WordPress の PVC が `Pending` のまま進まない
- [04-helm4-ssa-strategy](cases/04-helm4-ssa-strategy/)
  - Helm 4 で、Deployment の strategy を `Recreate` に変える `upgrade` が拒否される
- [05-acm-validation-record](cases/05-acm-validation-record/)
  - ACM の検証用レコードを、同じ名前のレコードがすでにあるゾーンに作れない

## Usage

command:

```bash
make up                     # Floci と EKS のクラスターを起動する
make list                   # ケースの名前を並べる
make verify CASE=<ケース名>  # 1 つのケースを確かめる
make verify-all             # 起動し直して全ケースを確かめる
make reset                  # 止めてから起動し直す
make down                   # 両方を止める
```

- `make verify`
  - 出力は `.logs/<ケース名>/` に残る。手順はケースごとの `verify.sh` にある
- 手で試すとき
  - `mise exec --` を前に付けると、Floci とそのクラスターに向ける環境変数が入る。例は `mise exec -- kubectl get nodes`

## How It Works

- ケース
  - `broken/` と `fixed/` は、Terraform のケースでは同じ state を、Kubernetes のケースでは同じクラスターを使う。`broken/` で問題を起こしたあと、`fixed/` に切り替えて直す
  - Terraform のケースでは、`apply` が通り次の `plan` が `No changes` になるところまで見る
- クラスター
  - Floci が EKS の API を受けて、k3s のコンテナとして起動する

`make up` がすること、接続先を固定する設定、Floci の細かい動作は [docs/floci.md](docs/floci.md) に書いた。

## Limitations

- 実物の AWS と同じとは限らない
  - 各ケースの結果は Floci で得たもの。実物の AWS や、問題が実際に起きたときとの違いは、ケースの README に書いた
- Floci に Docker のソケットを渡している
  - Floci は Docker の上で特権コンテナ（k3s）を起動できる。信頼できない環境では動かさない
- k3s の API サーバーのポートはすべてのアドレスで開く
  - 認証の無い要求は `401` で拒否された
- ほかの Floci と同時に動かさない
  - Floci が起動するコンテナとボリュームの名前は固定で、`make down` はそれを名前で消す
- Docker のディスクの空きを 10% 以上に保つ
  - 10% を切ると k3s のノードに `disk-pressure` の taint が付き、03 の Pod が置かれなくなる

## Tested Environment

- バージョン
  - Floci 2.6.0（EKS 1.36 は k3s v1.36.0+k3s1）
  - Terraform 1.15.8
  - AWS provider 6.64.0
  - AWS CLI 2.43.3
  - kubectl 1.36.3
  - Helm 4.2.4。04 では比べるために Helm 3.22.1 も使う
- マシン
  - macOS（Apple シリコン）
  - Docker は Colima
