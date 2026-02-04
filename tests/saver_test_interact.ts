import { SuiClient, getFullnodeUrl } from "@onelabs/sui/client";
import * as dotenv from "dotenv";
import { Ed25519Keypair } from '@onelabs/sui/keypairs/ed25519';
import { Transaction } from '@onelabs/sui/transactions';
import { AsyncCache } from "@onelabs/sui/transactions";
import { toHEX } from "@onelabs/sui/utils";
import { PublicKey } from "@onelabs/sui/cryptography";

dotenv.config();
const suiClient = new SuiClient({ url: "https://rpc-testnet.onelabs.cc:443" });

const MY_ADDRESS = process.env.PUBLIC_KEY!;
const secret_key = process.env.PRIVATE_KEY!;
const keypair = Ed25519Keypair.fromSecretKey(secret_key);

console.log(keypair.getPublicKey().toSuiAddress());

const packageId = "0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5";

const limiter_config = "0xb986fb7dea62d8847189c3564758d110eef4ef94cabcc47098d8e440cd7b5015";
const upgrade_cap = "0x8f43989fe759ce864e13bdfdcccce7e6591ff142352327f342d5442caab82549";
const yoct_cap = "0x88fbb2625043320a1dfadc517488132a34aec020af82bbaf3a2a0091e310b0bc";
const rd_config = "0x7456ceccc5821d4cc9cd21c78df4917285b2b04a82689734aa5ca5d5c3cbe79f";
const saver_config = "0x5e86ae5d12bbd849dca12922d685d4c898711a71702e8b6d6c90fbced6c403d8";
const sroct_cap = "0x237eaedcbd66ca58d524293f0ebad601caf43b6e86d11348f217c023ac3bc24e";
const mock_vault = "0xd14f36f89d2fa029d862a1b4623d8a0d44eb3a0044e2a843f77fb15d0a70d3df"; // OCT  YOCT 
const clock = "0x6";
const sroct_minter = "0xfcfb5d857c1171ec84a3c824d644d3329c7b4345112b0b5fc4af79defcd083c4";
const saver_yoct_vault = "0xf4971235c5a280a89935dd2057f1d8f750ce5b590ddaa8b72082b928083451f7";
const keeper_cap = "0xcbf6f3c66003879e96e29c55c660dd18a1808e1f3412587ddce2a67706ec2f3f";
const adapter_config = "0xdd64abfced82ce1d9fd22bb1194d5e8c3d189acf9bbadec28f795b047a917779";
const ut = "0x6f1075cc2cd2f24619e8d6bd91685c10064aff850e2a399693543968cc64c780";
const liquidate_limiter = "0xae3b7f93c0ab1193573615fbda9eb20654acfc3c62c82640c1e6fe67d16d7dce";
const rd_vault = "0x271d8b06443c34a427266d36bb17a05b8661540920010d5d5231c8e63b159c6f";
const user_info = "0xa716fc6e62ace1678ad5d1e893247792ee1eb97f8daf0b35d5d18c21e0a40eeb";
const rd_account = "0x887c351fb6c9151a503b59b2ae3c08f2cea91557ff7806c3dc0e8618df057b3e";

async function init_mock_vault() {
    const moduleName = "mock";
    const functionName = "create_vault";
    const coinType1 = '0x2::oct::OCT';
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const tx = new Transaction();
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType2],
        arguments: [
            tx.object(yoct_cap),
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function create_new_minter() {
    const moduleName = "saver";
    const functionName = "create_new_minter";
    const coinType = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType],
        arguments: [
            tx.object(sroct_cap),
            tx.object(saver_config),
            tx.object(limiter_config),
            tx.object(clock),
            tx.pure.u128(1e18),
            tx.pure.u128(0),
            tx.pure.u128(85000),
            tx.pure.u128(1000),
            tx.pure.address(MY_ADDRESS),
            tx.pure.u128(2e18),
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function create_saver_reverse() {
    const moduleName = "saver";
    const functionName = "init_vault_reserve";
    const coinType = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const tx = new Transaction();
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType],
        arguments: [
            tx.object(saver_config),
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}


async function add_new_token_to_minter(){
    const moduleName = "saver";
    const functionName = "create_vault";
    const coinType1 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType2],
        arguments: [
            tx.object(saver_config),
            tx.object(clock),
            tx.object(sroct_minter),
            tx.pure.u8(8),
            tx.pure.u128("1000000000000000000"),
            tx.pure.u128("1000000000000000000"),
            tx.pure.u128("1700000000000"),
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function grant_keeper_cap() {
    const moduleName = "saver";
    const functionName = "grant_keeper_cap";
    const coinType = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const tx = new Transaction();
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [],
        arguments: [
            tx.object(saver_config),
            tx.pure.address(MY_ADDRESS)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function  create_adapter_config() {
    const moduleName = "mock_adapter";
    const functionName = "create_adapter_config";
    const coinType1 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [],
        arguments: [
            tx.object(saver_config),
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function create_ut() {
    const moduleName = "mock_adapter";
    const functionName = "create_underlying_token_object";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType2, coinType3],
        arguments: [
            tx.object(adapter_config),
            tx.object(limiter_config),
            tx.pure.u8(9),
            tx.pure.u8(9),
            tx.pure.u128("1000000000000000000"),
            tx.pure.u128(0),
            tx.pure.u128(85000),
            tx.object(clock)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function create_liquidate_limiter() {
    const moduleName = "mock_adapter";
    const functionName = "create_liquidate_limiter";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType2, coinType3],
        arguments: [
            tx.object(adapter_config),
            tx.object(limiter_config),
            tx.pure.u128("1000000000000000000"),
            tx.pure.u128(0),
            tx.pure.u128(85000),
            tx.object(clock)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function create_rd_vault() {
    const moduleName = "redeem_pool";
    const functionName = "create_vault";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType3],
        arguments: [
            tx.object(rd_config),
            tx.pure.u8(9),
            tx.pure.u8(9)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function init_user_info() {
    const moduleName = "saver";
    const functionName = "init_user_info";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();

    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType2, coinType3],
        arguments: [
           tx.object(sroct_minter),
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function deposit() {
    const moduleName = "mock_adapter";
    const functionName = "deposit_underlying";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    const amount_to_deposit = 10000000;
    let coin_input = tx.splitCoins(
        tx.gas,
        [tx.pure.u64(amount_to_deposit)]
    );
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType2, coinType3],
        arguments: [
           tx.object(ut),
           tx.object(adapter_config),
           coin_input,
           tx.object(user_info),
           tx.object(saver_yoct_vault),
           tx.object(sroct_minter),
           tx.object(clock),
           tx.object(mock_vault)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function mint() {
    const moduleName = "mock_adapter";
    const functionName = "mint";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    // const amount_to_deposit = 1000000;
    // let coin_input = tx.splitCoins(
    //     tx.gas,
    //     [tx.pure.u64(amount_to_deposit)]
    // );
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType2, coinType3],
        arguments: [
            tx.object(ut),
            tx.object(adapter_config),
            tx.object(user_info),
            tx.object(sroct_minter),
            tx.object(clock),
            tx.pure.u64(6000000),
            tx.pure.address(MY_ADDRESS),
            tx.object(mock_vault)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}



async function burn() {
    const moduleName = "mock_adapter";
    const functionName = "burn";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
 
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType2, coinType3],
        arguments: [
            tx.object(adapter_config),
            tx.object(user_info),
            tx.object("0x4ac5d4d190673c3a77e9e07cd8fb65ea81b696e449fb4b5c75ea6caa3ef9796e"),
            tx.object(sroct_minter),
            tx.object(clock),
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}



async function repay() {
    const moduleName = "mock_adapter";
    const functionName = "repay";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    const amount_to_deposit = 13600000;
    let coin_input = tx.splitCoins(
        tx.gas,
        [tx.pure.u64(amount_to_deposit)]
    );
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType2, coinType3],
        arguments: [
            tx.object(adapter_config),
            tx.object(ut),
            coin_input,
            tx.object(user_info),
            tx.object(sroct_minter),
            tx.object(clock),
            tx.object(rd_config),
            tx.object(rd_vault),
            tx.object(mock_vault)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function init_rd_account() {
    const moduleName = "redeem_pool";
    const functionName = "create_account";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    // const amount_to_deposit = 13600000;
    // let coin_input = tx.splitCoins(
    //     tx.gas,
    //     [tx.pure.u64(amount_to_deposit)]
    // );
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType3],
        arguments: [
            tx.object(rd_config),
            tx.object(rd_vault)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function deposit_redeem_pool() {
    const moduleName = "redeem_pool";
    const functionName = "deposit";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    // const amount_to_deposit = 13600000;
    // let coin_input = tx.splitCoins(
    //     tx.gas,
    //     [tx.pure.u64(amount_to_deposit)]
    // );
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType3],
        arguments: [
            tx.object(rd_config),
            tx.object("0x3de533cf6c72d62d98fc3e64fe582ae9dab8731495dd05ae9e7ac7c8049bede5"),
            tx.object(rd_account),
            tx.object(rd_vault)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function rd_poke() {
    const moduleName = "redeem_pool";
    const functionName = "poke";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    // const amount_to_deposit = 13600000;
    // let coin_input = tx.splitCoins(
    //     tx.gas,
    //     [tx.pure.u64(amount_to_deposit)]
    // );
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType3],
        arguments: [
            tx.object(rd_account),
            tx.object(rd_vault),
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function claim() {
    const moduleName = "redeem_pool";
    const functionName = "claim";
    const coinType1 = "0x2::oct::OCT";
    const coinType2 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::yoct::YOCT';
    const coinType3 = '0x8e5909f570075f7bd98e82bc51c58bbd2791c341a55245019865a383995e05d5::sroct::SROCT';
    const tx = new Transaction();
    // const amount_to_deposit = 13600000;
    // let coin_input = tx.splitCoins(
    //     tx.gas,
    //     [tx.pure.u64(amount_to_deposit)]
    // );
    tx.moveCall({
        target: `${packageId}::${moduleName}::${functionName}`,
        typeArguments: [coinType1, coinType3],
        arguments: [
            tx.object(rd_account),
            tx.object(rd_vault),
            tx.pure.u64(13600000),
            tx.pure.address(MY_ADDRESS)
        ],
    });
    const result = await suiClient.signAndExecuteTransaction({
        signer: keypair,
        transaction: tx,
        options: {
            showEffects: true,
        }
    });

    console.log(result.digest);
}

async function main() {
    //await init_mock_vault();
    //await create_new_minter();
    //await create_saver_reverse();
    //await add_new_token_to_minter();
    //await grant_keeper_cap();
    //await create_adapter_config();
    //await create_ut();
    //await create_liquidate_limiter();
    //await create_rd_vault();
    //await init_user_info();
    await deposit();
    //await mint()
    //await burn();
    //await repay();
    //await init_rd_account();
    //await deposit_redeem_pool();
    //await rd_poke();
    //await claim();
}

main();